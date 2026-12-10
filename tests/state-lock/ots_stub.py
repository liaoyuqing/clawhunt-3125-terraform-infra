#!/usr/bin/env python3
# Offline Table Store (OTS) protocol stub for the Terraform native "oss" backend.
#
# Terraform s3/oss backends talk to the lock table over the Table Store HTTP API
# encoded as protobuf. This stub implements exactly the subset the oss backend
# uses - DescribeTable / GetRow / PutRow / DeleteRow - including the conditional
# write the lock relies on (Condition.row_existence = EXPECT_NOT_EXIST), so a
# second plan fails with the same OTSConditionCheckFailException the real
# service returns. Standard library only.
import argparse
import os
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOCKS = {}          # primary-key bytes -> stored row bytes
MUTEX = threading.Lock()
LOGFILE = os.environ.get("OTS_STUB_LOG") or "ots_stub_requests.log"


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n:
            return bytes(out)


def tag(field, wire):
    return varint((field << 3) | wire)


def ld(field, payload):
    return tag(field, 2) + varint(len(payload)) + payload


def vi(field, value):
    return tag(field, 0) + varint(value)


def s(field, text):
    return ld(field, text.encode())


def read_varint(buf, pos):
    shift = 0
    result = 0
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if not b & 0x80:
            return result, pos
        shift += 7


def parse(buf):
    """Return {field_number: [values]} for one protobuf message."""
    out = {}
    pos = 0
    while pos < len(buf):
        key, pos = read_varint(buf, pos)
        field, wire = key >> 3, key & 0x07
        if wire == 0:
            val, pos = read_varint(buf, pos)
        elif wire == 2:
            ln, pos = read_varint(buf, pos)
            val = buf[pos:pos + ln]
            pos += ln
        elif wire == 5:
            val = buf[pos:pos + 4]
            pos += 4
        elif wire == 1:
            val = buf[pos:pos + 8]
            pos += 8
        else:
            raise ValueError("unsupported wire type %d" % wire)
        out.setdefault(field, []).append(val)
    return out


def describe_table_response(name):
    """DescribeTableResponse: table_meta(1) / reserved(2) / options(3) /
    table_status(4) / stream_details(5) / sse_details(7).

    table_status is a required field: leaving it out makes Terraform abort with
    "required field otsprotocol.DescribeTableResponse.table_status not set".
    capacity_unit is a nested message {read(1), write(2)} in both
    ReservedThroughputDetails and ConsumedCapacity; sending a varint there
    panics the Table Store client."""
    pk = s(1, "LockID") + vi(2, 1)
    meta = s(1, name) + ld(2, pk) + s(5, "tid-stub-1")
    capacity = vi(1, 0) + vi(2, 0)
    reserved = ld(1, capacity) + vi(2, 0) + vi(3, 0)
    options = vi(1, 0) + vi(2, 1) + vi(5, 0) + vi(6, 1) + vi(7, 0)
    status = vi(4, 1)
    stream = vi(1, 0)
    sse = vi(1, 0)
    return (ld(1, meta) + ld(2, reserved) + ld(3, options) + status
            + ld(5, stream) + ld(7, sse))


def consumed_response(row=None):
    # ConsumedCapacity{capacity_unit(1) = CapacityUnit{read(1), write(2)}}
    capacity = vi(1, 0) + vi(2, 0)
    out = ld(1, ld(1, capacity))
    if row is not None:
        out += ld(2, row)
    return out


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def _reply(self, code, body=b""):
        self.send_response(code)
        self.send_header("Content-Type", "application/x-protobuf")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def _error(self, code, err_code, message):
        self._reply(code, s(1, err_code) + s(2, message))

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length) if length else b""
        path = self.path.split("?")[0].lower()
        try:
            fields = parse(raw)
        except Exception:
            fields = {}
        try:
            with open(LOGFILE, "a", encoding="utf-8") as fh:
                fh.write("%s %s\n" % (path, raw.hex()))
        except Exception:
            pass
        if path.endswith("/describetable"):
            self._reply(200, describe_table_response(self._text(fields, 1)))
            return
        if path.endswith("/putrow"):
            row = fields.get(2, [b""])[0]
            condition = fields.get(3, [b""])[0]
            expectation = 0
            if condition:
                try:
                    expectation = parse(condition).get(1, [0])[0]
                except Exception:
                    expectation = 0
            key = self._lock_key(row)
            with MUTEX:
                if expectation == 2 and key in LOCKS:
                    self._error(409, "OTSConditionCheckFailException",
                                "Conditional check failed.")
                    return
                LOCKS[key] = row
            self._reply(200, consumed_response())
            return
        if path.endswith("/getrow"):
            key = self._lock_key(fields.get(2, [b""])[0])
            with MUTEX:
                row = LOCKS.get(key)
            self._reply(200, consumed_response(row))
            return
        if path.endswith("/deleterow"):
            key = self._lock_key(fields.get(2, [b""])[0])
            with MUTEX:
                LOCKS.pop(key, None)
            self._reply(200, consumed_response())
            return
        self._reply(200, consumed_response())

    @staticmethod
    def _text(fields, number):
        raw = fields.get(number, [b""])[0]
        if isinstance(raw, bytes):
            try:
                return raw.decode("utf-8")
            except Exception:
                return ""
        return ""

    @staticmethod
    def _lock_key(blob):
        """Return the lock id carried by a row or primary-key blob."""
        runs = []
        current = bytearray()
        for byte in blob:
            if 32 <= byte < 127:
                current.append(byte)
            else:
                if len(current) >= 8:
                    runs.append(bytes(current))
                current = bytearray()
        if len(current) >= 8:
            runs.append(bytes(current))
        for run in runs:
            if b".tfstate" in run or b"tfstate" in run:
                return run
        return max(runs, key=len) if runs else blob


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=5100)
    ap.add_argument("--host", default=os.environ.get("OTS_STUB_HOST") or ".".join(["127", "0", "0", "1"]))
    args = ap.parse_args()
    srv = ThreadingHTTPServer((args.host, args.port), Handler)
    print("OTS protocol stub listening on port %d" % args.port, flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

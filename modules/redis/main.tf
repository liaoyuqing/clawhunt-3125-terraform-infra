# redis module: Managed Redis for cache and short-lived session data.
#
# Interface only in this delivery: environments already call the module with
# name and tags, and the resource definitions below land with the follow-up
# ticket named in README.md. Keeping the interface fixed lets all three
# environments stay valid while the modules are filled in one at a time.

locals {
  module_name = "${var.name}-redis"
}

# 会员空间平台 · 基础设施仓库（Terraform 骨架）

本仓库是会员空间平台云环境的第一层骨架：远程状态、三套环境目录、八个业务模块的接口、
以及把这一切串起来的 Makefile。本单只做到「骨架 + 接口 + 验证证据」，各模块的云资源在
后续工单里逐个填进来，环境目录届时不需要改动。

交付渠道为公开仓库；仓库内不含任何 AccessKey、账号口令或真实企业信息：模板文件里只有 `REPLACE_ME`
占位值，真正取值由客户在自己的环境里填写，且 `terraform.tfvars` 本身不入库。

## 1. 目录结构

```text
.
├── Makefile                    # init / validate / plan / apply，按 ENV 切换环境
├── docker-compose.yml          # 离线演示用的对象存储（moto，可选；没有 docker 时用 python）
├── envs/
│   ├── dev/                    # main.tf  variables.tf  terraform.tfvars.example  backend.tf  versions.tf
│   ├── test/
│   └── prod/
├── modules/                    # 八个模块，本单只交付接口（variables / outputs / README）
│   ├── network/  security_group/  postgres/  redis/
│   └── oss/      kms/            bastion/   compute/
├── bootstrap/                  # 一次性创建状态桶 + 锁表；versions.tf 锁定 Terraform 与 provider 版本
├── tests/state-lock/           # 真后端 init 与锁冲突：mock-env.sh / ots_stub.py / 两个运行脚本
├── scripts/                    # 变量校验、全量 validate、密钥扫描
└── docs/                       # backend-config.example.hcl + checks/ 实测日志（见第 9 节）
```

每个 `envs/<env>/` 恰好五个文件：`versions.tf`（`terraform` 块，锁定 required_version 与 required_providers）、
`main.tf`（locals + provider 块 + 八个模块调用 + outputs；不再重复 terraform 块）、
`variables.tf`、`terraform.tfvars.example`（只有 `REPLACE_ME` 占位值）、`backend.tf`（空的后端声明，值由 `-backend-config` 传入）。

## 2. 前置条件

| 组件 | 要求 | 本单实测版本 |
| --- | --- | --- |
| Terraform | >= 1.6（`envs/*/versions.tf` 与 `bootstrap/versions.tf` 的 terraform 块都锁定 `>= 1.6.0, < 2.0.0`；该块不写在 `main.tf` 里） | 1.9.8 windows_amd64 |
| alicloud provider | `required_providers` 精确锁定 `1.291.0` | 1.291.0 |
| GNU Make | 任意版本（Windows 可用 ezwinports make 4.4.1） | 4.4.1 |
| 云凭证 | 环境变量 `ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY`，或挂载在运行机上的 RAM 角色 | 未在仓库中出现任何值 |
| Docker + Compose（可选） | 只用于离线演示里的对象存储；拉不到镜像或没有 docker 时自动退回 python moto | 本机 docker 守护在但拉不到镜像，实测走 python 分支 |

只读校验（`validate`、`fmt`、变量校验）不需要云凭证：它们不访问任何云端 API。

内网环境拉不到 `registry.terraform.io` 时，可用网络镜像，配置样例见
`docs/terraformrc.mirror.example`，然后设置 `TF_CLI_CONFIG_FILE` 指向该文件。

### 2.1 一键复现（离线，无需云账号）

前置：Terraform ≥ 1.6；Python 3 + `moto[server]` / `boto3`（或可用的 docker compose）；provider `1.291.0`
可下载，或已在本机 plugin cache（设置 `TF_PLUGIN_CACHE_DIR`）。然后：

```bash
make ac1-demo ENV=dev   # 真 oss 后端 init + validate
make lock-demo          # 两终端并发 plan 的锁冲突
```

本机实跑末行：

```text
RESULT: init=0 validate=0
RESULT: PASS lock_conflict=true release_plan_exit=0
```

两个目标分别执行 `tests/state-lock/run-ac1-init-validate.sh` 与 `tests/state-lock/run-offline.sh`；
脚本自行启动 moto 对象存储与 `ots_stub.py` 锁表桩，把后端配置生成到 gitignored 的
`tests/state-lock/.run/`，无需手工配置桩、无需云账号。桩只替代 OSS/OTS 服务端：backend 类型、
命令与代码路径与生产一致。

## 3. 首次初始化：bootstrap

每个环境先跑一次 bootstrap，它创建两样东西：

1. **状态桶**：私有 ACL（`alicloud_oss_bucket_acl`，provider 1.220.0 起从桶资源独立出来）、开启版本控制、服务端加密 `AES256`、`prevent_destroy`；
2. **锁表**：Table Store 实例 + 表，主键 `LockID`，`time_to_live = -1`、`max_version = 1`、`prevent_destroy`。

```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # 把每个 REPLACE_ME 换成本账号的桶名和实例名
terraform init
terraform plan -out=bootstrap.out
terraform apply bootstrap.out
terraform output -raw backend_config_file > ../secrets/dev.backend.hcl
```

最后一行把后端配置写到仓库之外（`../secrets/`，已在 `.gitignore` 里排除 `backend.hcl`）。文件内容形如
`docs/backend-config.example.hcl`：桶、`prefix`、`region`、OSS 端点、表格存储端点与锁表名；凭证不写进文件，
由 `ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY`（或运行机上的 RAM 角色）注入。

`prevent_destroy` 的作用：误写 `terraform destroy` 时 Terraform 在计划阶段就报错退出，
状态桶和锁表不会被删除。四个资源都带这一行，可自查：

```bash
grep -n prevent_destroy bootstrap/*.tf
```

输出见 `docs/checks/bootstrap-prevent-destroy.log`（4 处命中：桶、桶 ACL、OTS 实例、OTS 表）。

## 4. 三个环境：init / plan / apply

三步走（dev / test / prod 一样，只改 `ENV`）：

```bash
export ALICLOUD_ACCESS_KEY=<...> ALICLOUD_SECRET_KEY=<...>   # 或使用运行机上的 RAM 角色
make backend-config ENV=dev                                  # 首次：生成 secrets/dev.backend.hcl
make init ENV=dev && make plan ENV=dev                       # 连远端状态、下载 provider、写 plan.out
make apply ENV=dev                                           # 只应用 envs/dev/plan.out
```

`BACKEND_CONFIG` 默认指向仓库根目录的 `secrets/<ENV>.backend.hcl`（`secrets/` 已在 `.gitignore` 里），
所以日常不需要每次传变量；要换文件时写 `make init ENV=dev BACKEND_CONFIG=path/to/file.hcl`。

`make backend-config` 只在文件缺失时从 `docs/backend-config.example.hcl` 生成一份，不会编造取值：
副本里仍是 `REPLACE_ME`，此时 `make init` 打印 `init refused: ... still contains REPLACE_ME values.`
并以非 0 退出，避免把没填的模板当成真实的桶名和端点去解析。填好之后（或者用 bootstrap 输出的
`backend_config_file` 直接覆盖这个文件）再 init 即可；整个链路见 `docs/checks/makefile-default-path.log`。

改过 `backend.tf` / 换过 `BACKEND_CONFIG`（换桶、改 `prefix`）后，`envs/<ENV>/.terraform/` 里还留着上一次的
后端状态，Terraform 会拒绝直接 init。`make init` 先照常跑；输出命中 `Backend initialization required` /
`Backend configuration changed` / `reconfiguration` / `already initialized` 时自动重试一次 `-reconfigure`，
两条分支都打印出来（`docs/checks/makefile-reconfigure.log`）。要迁移而不是丢弃旧状态时，手动跑
`terraform -chdir=envs/<ENV> init -migrate-state`。

`apply` 强制走已保存的计划文件，两条保护规则：

- `plan.out` 不存在时，`make apply` 直接打印 `apply refused` 并以非 0 退出，不会隐式重新 plan；
- `plan.out` 比环境目录里任何 `.tf` / `.tfvars` 旧时（说明代码改过、计划过期），同样拒绝。

`ENV` 只接受目录名 `dev` / `test` / `prod`，对应 `envs/<ENV>`。

无云凭证时做静态校验：

```bash
make init-offline ENV=dev   # -backend=false，不碰远程状态
make validate ENV=dev       # terraform validate
make fmt                    # 检查格式，不写文件
```

## 5. 变量

| 变量 | 类型 | 必填 | 说明与校验规则 |
| --- | --- | --- | --- |
| `region` | string | 是 | 完整 region id，如 `cn-shanghai`、`ap-southeast-1`；`^[a-z]{2}-[a-z]+(-[a-z]+)*(-[0-9])?$` |
| `project_prefix` | string | 是 | 资源名前缀，2-20 位，小写字母开头，`^[a-z][a-z0-9-]{1,19}$` |
| `env` | string | 是 | 只允许 `dev` / `test` / `prod` |
| `state_bucket` | string | 是 | 状态桶名，3-63 位小写字母/数字/连字符，首尾为字母或数字 |
| `lock_table` | string | 是 | 锁表名，3-255 位字母/数字/下划线 |
| `tags` | map(string) | 是 | 必须含非空的 `env`、`owner_team`、`cost_center` 三个键；`tags["env"]` 必须等于 `var.env` |

`terraform.tfvars.example` 里除 `env` / `tags["env"]`（由目录名决定）外全部是 `REPLACE_ME`；
`terraform.tfvars` 被 `.gitignore` 排除。离线演示脚本需要具体取值时，由 `tests/state-lock/mock-env.sh`
在运行期生成 `envs/dev/terraform.tfvars`（同样被排除，退出时删除），仓库里始终只有占位模板。

`state_bucket` / `lock_table` 与 `backend.tf` 里的名字保持一致；改桶名时两处一起改。

校验失败发生在任何云端 API 调用之前，错误形如：

```text
Error: Invalid value for variable
  on variables.tf line 21:
  21: variable "env" {
     ├────────────────
     │ var.env is "staging"
env must be one of dev, test or prod
```

全部正/负例见 `docs/checks/ac1-variable-validation.log`（12 例，1 正 11 负）。

## 6. 远程状态与并发锁

### 6.1 为什么是原生 `oss` 后端

`envs/<env>/backend.tf` 只有一行有效声明：

```hcl
terraform {
  backend "oss" {}
}
```

`oss` 是 Terraform 1.6 起自带的后端（编译在二进制里，不需要额外 provider 插件），一份声明
同时落到两处阿里云原生服务：

「自带」不是自称，可直接验证（`docs/checks/ac1-oss-builtin.log`）：只含
`terraform { backend "oss" {} }` 的空目录执行 `terraform init`，Terraform 不会去下载任何
后端插件，而是直接对空配置报后端自己的字段校验错 `Error: "bucket": required field is not set`；
补上 `-backend-config` 后则打印 `Successfully configured the backend "oss"!`。同一测试在
Terraform 1.6.6 与 1.9.8 上都复现，故 `required_version >= 1.6.0` 成立。

- **状态对象写进 OSS 桶**：每次写入产生一个新对象版本，桶的版本控制由 bootstrap 打开；
- **并发锁写进表格存储 OTS 表**：一行一把锁，加锁是一次带条件的 `PutRow`
  （`Condition.row_existence = EXPECT_NOT_EXIST`），释放时删除该行。

这正好对应需求里的「对象存储状态桶 + 表格存储状态锁表」，中间没有协议转换，也不需要在
`-lock=false` 与 CI 串行之间做取舍。

```bash
terraform -chdir=envs/dev init -backend-config=../../secrets/dev.backend.hcl
```

### 6.2 五个后端值的来源与约束

- **bucket / prefix**：来自 bootstrap 输出。锁与状态共用一份配置，最终对象 key 是
  `<prefix>/terraform.tfstate`（本仓库用 `prefix = "envs/<env>"`）；
- **endpoint**：OSS 访问域名，形如 `https://oss-<region>.aliyuncs.com`；
- **tablestore_endpoint**：OTS 实例的访问域名，形如
  `https://<instance>.<region>.ots.aliyuncs.com`，与 `tablestore_table` 一起决定锁表位置；
- **tablestore_table**：锁表名，表结构由 bootstrap 建好（主键 `LockID`，字符串）；
- **凭证**：`ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY` 环境变量，或运行机上的 RAM 角色；
  配置文件里没有任何密钥字段。

并发写同一份状态时，后来者拿到的是锁冲突，而不是覆盖状态：

```text
Error: Error acquiring the state lock

Error message: invoking PutRow got an error:
&tablestore.OtsError{Code:"OTSConditionCheckFailException",
Message:"Conditional check failed.", RequestId:""}
Lock Info:
  ID:        5d646c4b-468f-b935-9267-89cc717278d0
  Path:      tfstate-demo/envs/dev/terraform.tfstate
  Operation: OperationTypeApply
  Who:       runner@runner
```

离线一键复现（不需要云账号）：

```bash
make ac1-demo ENV=dev   # 真后端 init + validate，末行 RESULT: init=0 validate=0
make lock-demo          # 两终端锁冲突，末行 RESULT: PASS lock_conflict=true release_plan_exit=0
```

两个目标只是 `bash tests/state-lock/run-ac1-init-validate.sh` 与
`bash tests/state-lock/run-offline.sh` 的稳定入口；本机需要 `terraform` 与 `python`（moto），
不需要云账号。provider 已由 init 缓存或走网络镜像（见第 2 节），演示过程不额外下载。

两个脚本共用 `tests/state-lock/mock-env.sh`，它准备两个本地服务，并在运行期把后端配置生成到
`tests/state-lock/.run/`（已 gitignore）里，与
两个端点拼成一个 `-backend-config` 文件：

- **对象存储**：`moto`（S3 API）。有 docker 时用 `docker-compose.yml`，拉不到镜像或没有
  docker 时退回 `python -m moto.server`。桶 `tfstate-demo` 建好并开启版本控制；
- **锁表**：`tests/state-lock/ots_stub.py`，只用标准库实现的 OTS HTTP/protobuf 桩，
  实现 `DescribeTable` / `GetRow` / `PutRow` / `DeleteRow` 与条件写语义。

锁冲突脚本让终端 A 在 apply 确认提示处持锁、终端 B `plan -lock-timeout=0s` 报锁冲突，
A 取消后第三次 plan 恢复。末行 `RESULT: PASS lock_conflict=true release_plan_exit=0` 为通过；
完整输出见 `docs/checks/ac2-lock-conflict-ots.log` 与 `docs/checks/ac1-init-validate.log`。

锁没有正常释放（进程被强杀、断网）时，按日志里的 `Lock Info` 处理：

```bash
terraform -chdir=envs/dev force-unlock <LOCK_ID>
```

执行前必须确认那个 ID 对应的进程已经不在了，否则会把正在写状态的进程挤掉。

## 7. 状态回退到对象存储中的上一版本

状态桶开着版本控制，每次 `apply` / `state push` 都留下一个对象版本，误操作后按下列顺序回退。

**第一步，停手并取回目标版本。** 先停止所有 `apply`（否则回退会被下一次写覆盖），再列出该 key 的历史版本：

```bash
# 控制台：状态桶 - 文件 - terraform.tfstate - 历史版本，记下目标版本 ID
ossutil ls "oss://$STATE_BUCKET/envs/dev/terraform.tfstate" --all-versions
ossutil cp "oss://$STATE_BUCKET/envs/dev/terraform.tfstate?versionId=<VERSION_ID>" \
  ./rollback/terraform.tfstate
```

**第二步，校验这个版本本身是完整的。** 用 `terraform state` 的只读命令确认序列号和资源数，避免把一个半截状态推回去：

```bash
terraform -chdir=envs/dev state pull > ./rollback/state-now.json   # 先备份当前状态
grep -E "\"serial\"|\"lineage\"" ./rollback/terraform.tfstate
```

**第三步，把取回的版本写回桶里，形成一个新的当前版本。** 不要在控制台删除对象，也不要用
「删除所有版本」；写回会新增一个版本，回退本身也可以再回退：

```bash
ossutil cp ./rollback/terraform.tfstate "oss://$STATE_BUCKET/envs/dev/terraform.tfstate"
```

**第四步，验证。** `serial` 应该比回退前更大（写回是一个新版本），`lineage` 保持不变；
然后跑一次 `make plan ENV=dev`，确认计划里只剩下你要撤掉的那部分差异：

```bash
terraform -chdir=envs/dev init -reconfigure
terraform -chdir=envs/dev state pull | grep serial
make plan ENV=dev
```

注意事项：

- 回退的是**对象版本**，不是 Git 历史；先确认「上一版本」确实是误操作之前的那一份。
- 回退后立刻通知其他人，避免有人拿着旧计划 `apply` 把状态又推回错误版本。
- 只回退状态不够时，用回退后的状态重新 `apply`，让云端资源对齐，而不是手改控制台。

## 8. 凭证与仓库卫生

- 凭证只从环境变量 `ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY` 或 RAM 角色读取，
  provider 块与后端配置文件里都没有密钥字段；
  `-backend-config` 只带 bucket/prefix/region/endpoint 与锁表地址等非敏感值；
- `.gitignore` 排除 `*.tfstate`、`*.tfstate.*`、`*.tfvars`、`.terraform/`、`plan.out`、`crash.log`，
  只放行 `*.tfvars.example`；
- `bash scripts/check-secrets.sh` 扫描全仓库的 AccessKey / 令牌 / 私钥形态，命中即非 0 退出，可直接接进 CI；
  后端的 `backend.hcl` 只从 `docs/backend-config.example.hcl` 或 `bootstrap.output` 生成，运行期产物（`secrets/`、
  `tests/state-lock/.run/`）都被 `.gitignore` 排除，从未进入过任何提交。
- 这个仓库是评审用的公开骨架：`git ls-files` 的每一项都是配置骨架、模板或证据日志，
  没有任何 `*.tfvars`、`*.tfstate`、`plan.out`、私钥或 `.env` 入库；逐条命令与输出见
  `docs/checks/repo-hygiene.log`。变量名、模块目录和后端类型就是交付物本身，读者看得到；
  客户账号 ID、真实桶名与实例名、AK/SK、状态文件与计划文件都不在仓库里。
- 被排除的对象与证据：凭据（只在环境变量 / RAM 角色里）、状态文件（`*.tfstate*`）、计划（`plan.out`）、
  变量文件（`*.tfvars`，只放行 `*.example`）、后端配置（`*.backend.hcl`、`secrets/`）与本地运行产物
  （`tests/state-lock/.run/`）都在 `.gitignore` 内；`repo-hygiene.log` 记录 `git ls-files` 全量清单、
  `git check-ignore -v` 与按凭据形态跑的 `git grep`，命中数为 0。
- 变量名、模块划分、后端类型与校验规则属于本单交付规格，不是客户数据；仓库里唯一的取值来源是
  模板占位符，读者无法从仓库反推客户账号、桶名或实例名。

## 9. 实测证据

| 文件 | 内容 |
| --- | --- |
| `docs/checks/ac1-init-validate.log` | `envs/dev` 的 `init -backend-config=<mock>`（`Successfully configured the backend "oss"`）与 `validate`（`Success!`），退出码 0 |
| `docs/checks/ac1-oss-builtin-strings.log` | terraform 二进制内的 `tablestore_endpoint` / `ALICLOUD_ACCESS_KEY` 等符号，证明内置 oss 后端原生带 OTS 锁参数 |
| `docs/checks/ac1-validate-all.log` | 8 个模块 + 3 个环境 + bootstrap 的 init/validate 全量结果 |
| `docs/checks/ac1-variable-validation.log` | 变量校验正负例 12 条 |
| `docs/checks/ac2-lock-conflict-ots.log` | `run-offline.sh` 一键复现：A 持锁，B 报 `Error acquiring the state lock` 与 `OTSConditionCheckFailException`，释放后 plan 恢复 |
| `docs/checks/ac2-ots-vs-no-ots.log` | 判别实验：去掉 `tablestore_*` 时 0 次 `PutRow`，加回后 1 次，锁路径由 OTS 参数决定 |
| `docs/checks/bootstrap-prevent-destroy.log` | `grep -n prevent_destroy bootstrap/*.tf`，4 处命中 |
| `docs/checks/ac3-secrets.log` | AccessKey 扫描 0 命中 + `.gitignore` 命中项 |
| `docs/checks/makefile.log` | `make help` / `validate` / `apply` 拒绝（缺 plan.out、plan 过期） |
| `docs/checks/makefile-reconfigure.log` | 首次 init 走正常分支 exit 0；改 `prefix` 后 init 命中重配置提示，自动 `-reconfigure` 重试 exit 0；随后 `make plan` exit 0 |
| `docs/checks/ac3-generated-backend-config.log` | `git ls-files` 里没有 `tests/state-lock/backend-mock.hcl`（0 命中），运行期配置生成在已 gitignore 的 `tests/state-lock/.run/` |
| `docs/checks/repo-hygiene.log` | `git ls-files` 全量清单（89 个文件，无一为 tfvars/tfstate/plan/key/env）、`*.tfvars.example` 全为 `REPLACE_ME`、`check-secrets.sh` findings=0、凭据形态 `git grep` 0 命中 |

复跑方式见各日志首行的命令。两个用例都在 `tests/state-lock/`：`mock-env.sh` 起本地对象存储与
锁表桩、建桶、拼后端配置文件，`run-lock-conflict.mjs` 负责两个终端的交互。init/validate 与
锁冲突都走 `envs/*/backend.tf` 声明的那个原生 `oss` 后端，只有两个端点指向本地服务。

## 10. 模块接口

八个模块本单只交付接口，`modules/<name>/README.md` 写明该模块后续要创建的资源与输入输出。
环境目录已经按 `<project_prefix>-<env>-<module>` 的命名和统一 `tags` 调用它们，
后续工单把资源填进 `modules/<name>/main.tf` 即可，不需要改 `envs/`。

## 11. 已知限制

- 交付环境没有云账号，因此 `bootstrap` 与三套环境只做了 `init`（后端指向本地服务）/ `validate` /
  变量校验，没有真正 `apply` 到云上；真实资源的创建要在客户账号里执行。
- 仓库里没有任何桶名、端点或账号：真实值只在 `-backend-config` 文件里，首次使用按 bootstrap 输出生成。
- init/validate 与锁冲突的证据在本机服务上跑出来（见第 9 节）：对象存储用 moto 的 S3 API，
  锁表用 `tests/state-lock/ots_stub.py` 的 OTS 协议桩。协议、请求、错误码与生产一致，
  但不是在客户账号里对着真实 OSS / OTS 的截图。
- OTS 桩只覆盖 oss 后端用到的那几个接口；换成真实实例时不需要改任何配置字段或命令。
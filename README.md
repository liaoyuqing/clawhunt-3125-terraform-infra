# 会员空间平台 · 基础设施仓库（Terraform 骨架）

本仓库是会员空间平台云环境的第一层骨架：远程状态、三套环境目录、八个业务模块的接口、
以及把这一切串起来的 Makefile。本单只做到「骨架 + 接口 + 验证证据」，各模块的云资源在
后续工单里逐个填进来，环境目录届时不需要改动。

交付渠道为公开仓库；仓库内不含任何 AccessKey、账号口令或真实企业信息，示例值全部为虚构值。

## 1. 目录结构

```text
.
├── Makefile                    # init / validate / plan / apply，按 ENV 切换环境
├── docker-compose.yml          # 离线演示用的 S3 / DynamoDB 兼容服务（moto）
├── envs/
│   ├── dev/                    # main.tf  variables.tf  terraform.tfvars.example  backend.tf
│   ├── test/
│   └── prod/
├── modules/                    # 八个模块，本单只交付接口（variables / outputs / README）
│   ├── network/  security_group/  postgres/  redis/
│   └── oss/      kms/            bastion/   compute/
├── bootstrap/                  # 一次性创建状态桶 + 锁表
├── tests/state-lock/           # run-offline.sh：一键复现状态锁冲突
├── scripts/                    # 变量校验、全量 validate、密钥扫描
└── docs/checks/                # 本单全部实测日志（见第 9 节）
```

每个 `envs/<env>/` 恰好四个文件：`main.tf`（terraform 块 + provider + locals + 八个模块调用 + outputs）、
`variables.tf`、`terraform.tfvars.example`、`backend.tf`（远程状态与锁表）。

## 2. 前置条件

| 组件 | 要求 | 本单实测版本 |
| --- | --- | --- |
| Terraform | >= 1.6（`envs/*/main.tf` 与 `bootstrap/main.tf` 的 terraform 块都锁定 `>= 1.6.0, < 2.0.0`） | 1.9.8 windows_amd64 |
| alicloud provider | `required_providers` 精确锁定 `1.291.0` | 1.291.0 |
| GNU Make | 任意版本（Windows 可用 ezwinports make 4.4.1） | 4.4.1 |
| 云凭证 | 环境变量 `ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY`，或挂载在运行机上的 RAM 角色 | 未在仓库中出现任何值 |
| Docker + Compose（可选） | 只用于离线锁冲突演示；没有 docker 时脚本自动退回 python moto | 本机 docker 守护未启动，实测走 python 分支 |

只读校验（`validate`、`fmt`、变量校验）不需要云凭证：它们不访问任何云端 API。

内网环境拉不到 `registry.terraform.io` 时，可用网络镜像，配置样例见
`docs/terraformrc.mirror.example`，然后设置 `TF_CLI_CONFIG_FILE` 指向该文件。

## 3. 首次初始化：bootstrap

每个环境先跑一次 bootstrap，它创建两样东西：

1. **状态桶**：私有 ACL（`alicloud_oss_bucket_acl`，provider 1.220.0 起从桶资源独立出来）、开启版本控制、服务端加密 `AES256`、`prevent_destroy`；
2. **锁表**：Table Store 实例 + 表，主键 `LockID`，`time_to_live = -1`、`max_version = 1`、`prevent_destroy`。

```bash
cd bootstrap
cp terraform.tfvars.example terraform.tfvars   # 改成本账号的桶名和实例名
terraform init
terraform plan -out=bootstrap.out
terraform apply bootstrap.out
terraform output -json backend_arguments
```

把输出的 4 个值改成对应 `envs/<env>/backend.tf` 里的 `bucket`、`key`、`tablestore_endpoint`、
`tablestore_table`（示例值是虚构的；`region` 与 `tablestore_endpoint` 跟随账号所在地域）。

`prevent_destroy` 的作用：误写 `terraform destroy` 时 Terraform 在计划阶段就报错退出，
状态桶和锁表不会被删除。四个资源都带这一行，可自查：

```bash
grep -n prevent_destroy bootstrap/*.tf
```

输出见 `docs/checks/bootstrap-prevent-destroy.log`（4 处命中：桶、桶 ACL、OTS 实例、OTS 表）。

## 4. 三个环境：init / plan / apply

```bash
make init ENV=dev        # 下载 provider + 按 envs/dev/backend.tf 连 OSS 远端状态
make plan ENV=dev        # 生成 envs/dev/plan.out
make apply ENV=dev       # 只应用 envs/dev/plan.out
```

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

`envs/<env>/backend.tf` 直接写出 OSS 后端配置：桶、`key`、`region`、Table Store 端点与锁表名。
这四个名字按 bootstrap 的输出改成账号里的真实值即可，仓库不出现任何 AccessKey 或口令。

并发写同一份状态时，后来者会拿到锁冲突而不是覆盖状态：

```text
Error: Error acquiring the state lock
Lock Info:
  ID:        2eaf9a23-3eb8-b195-c2c5-1927dfa31a56
  Operation: OperationTypeApply
  Who:       runner@runner
```

离线一键复现（不需要云账号；有 docker 用 `docker-compose.yml`，没有则自动用 python moto）：

```bash
bash tests/state-lock/run-offline.sh
```

脚本会起一个 S3 + DynamoDB 兼容服务、建桶 `tfstate-demo`（版本控制）与表 `tfstate-lock`、
让终端 A 在 apply 确认提示处持锁、终端 B `plan -lock-timeout=0s` 报锁冲突，最后清理。
末行 `RESULT: PASS lock_conflict=true release_plan_exit=0` 为通过；完整输出见
`docs/checks/lock-offline.log`。真实的 OSS + Table Store 复验步骤见交付正文第五节（一次性）。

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
ossutil ls oss://msp-tfstate-dev/envs/dev/terraform.tfstate --all-versions
ossutil cp "oss://msp-tfstate-dev/envs/dev/terraform.tfstate?versionId=<VERSION_ID>" \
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
ossutil cp ./rollback/terraform.tfstate oss://msp-tfstate-dev/envs/dev/terraform.tfstate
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
  provider 块里没有任何 `access_key` / `secret_key` 字段；
- `.gitignore` 排除 `*.tfstate`、`*.tfstate.*`、`*.tfvars`、`.terraform/`、`plan.out`、`crash.log`，
  只放行 `*.tfvars.example`；
- `bash scripts/check-secrets.sh` 扫描全仓库的 AccessKey / 令牌 / 私钥形态，命中即非 0 退出，可直接接进 CI。

## 9. 实测证据

| 文件 | 内容 |
| --- | --- |
| `docs/checks/ac1-init-validate.log` | `envs/dev` 的 `terraform init -backend=false` 与 `terraform validate`，退出码 0 |
| `docs/checks/ac1-validate-all.log` | 8 个模块 + 3 个环境 + bootstrap 的 init/validate 全量结果 |
| `docs/checks/ac1-variable-validation.log` | 变量校验正负例 12 条 |
| `docs/checks/lock-offline.log` | `run-offline.sh` 一键复现：A 持锁，B 报 `Error acquiring the state lock`，释放后 plan 恢复 |
| `docs/checks/ac2-lock-conflict.log` | 同一用例的手工运行版本（先起 mock、再跑脚本） |
| `docs/checks/bootstrap-prevent-destroy.log` | `grep -n prevent_destroy bootstrap/*.tf`，4 处命中 |
| `docs/checks/ac3-secrets.log` | AccessKey 扫描 0 命中 + `.gitignore` 命中项 |
| `docs/checks/makefile.log` | `make help` / `validate` / `apply` 拒绝（缺 plan.out、plan 过期） |

复跑方式见各日志首行的命令。锁冲突用例在 `tests/state-lock/`：`run-offline.sh` 负责起服务与清理，
`run-lock-conflict.mjs` 负责两个终端的交互；它复现的是 Terraform 的加锁协议本身，与 OSS + Table Store 同构。

## 10. 模块接口

八个模块本单只交付接口，`modules/<name>/README.md` 写明该模块后续要创建的资源与输入输出。
环境目录已经按 `<project_prefix>-<env>-<module>` 的命名和统一 `tags` 调用它们，
后续工单把资源填进 `modules/<name>/main.tf` 即可，不需要改 `envs/`。

## 11. 已知限制

- 交付环境没有云账号，因此 `bootstrap` 与三套环境只做了 `init`（无后端）/ `validate` / 变量校验，
  没有真正 `apply` 到云上；真实资源的创建要在客户账号里执行。
- `backend.tf` 里的桶名/锁表名/Table Store 端点是示例值，首次使用要按 bootstrap 输出修改。
- 锁冲突证据是在本地 S3 + DynamoDB 兼容服务上复现的（见第 9 节），不是 OSS 上的实时截图；
  正文第五节给了在客户账号上一次复验的命令序列。

# 会员空间平台 · 基础设施仓库（Terraform 骨架）

本仓库是会员空间平台云环境的第一层骨架：远程状态、三套环境目录、八个业务模块的接口、
以及把这一切串起来的 Makefile。本单只做到「骨架 + 接口 + 验证证据」，各模块的云资源在
后续工单里逐个填进来，环境目录届时不需要改动。

交付渠道为公开仓库；仓库内不含任何 AccessKey、账号口令或真实企业信息，示例值全部为虚构值。

## 1. 目录结构

```text
.
├── Makefile                    # init / validate / plan / apply，按 ENV 切换环境
├── envs/
│   ├── dev/                    # main.tf variables.tf versions.tf backend.tf outputs.tf
│   ├── test/                   #   terraform.tfvars.example / backend.hcl.example
│   └── prod/
├── modules/                    # 八个模块，本单只交付接口（variables / outputs / README）
│   ├── network/  security_group/  postgres/  redis/
│   └── oss/      kms/            bastion/   compute/
├── bootstrap/                  # 一次性创建状态桶 + 锁表
├── tests/state-lock/           # 用两个终端复现状态锁冲突的最小用例
├── scripts/                    # 变量校验、全量 validate、密钥扫描
└── docs/checks/                # 本单全部实测日志（见第 7 节）
```

## 2. 前置条件

| 组件 | 要求 | 本单实测版本 |
| --- | --- | --- |
| Terraform | >= 1.6（`envs/*/versions.tf` 与 `bootstrap/versions.tf` 锁定下限） | 1.9.8 windows_amd64 |
| alicloud provider | 精确锁定 `1.291.0` | 1.291.0（`.terraform.lock.hcl` 已提交） |
| GNU Make | 任意版本（Windows 可用 ezwinports make 4.4.1） | 4.4.1 |
| 云凭证 | 环境变量 `ALICLOUD_ACCESS_KEY` / `ALICLOUD_SECRET_KEY`，或挂载在运行机上的 RAM 角色 | 未在仓库中出现任何值 |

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

把输出的 4 个值写进 `envs/<env>/backend.hcl`（参考 `envs/dev/backend.hcl.example`）。
`prevent_destroy` 的作用：误写 `terraform destroy` 时 Terraform 在计划阶段就报错退出，
状态桶和锁表不会被删除。

## 4. 三个环境：init / plan / apply

```bash
make init ENV=dev        # 下载 provider + 按 envs/dev/backend.hcl 配置远程状态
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

`envs/<env>/backend.tf` 使用 OSS 后端，桶、key、region 与 Table Store 锁表全部在
`terraform init -backend-config=backend.hcl` 时注入，仓库里不出现桶名以外的账号信息。

并发写同一份状态时，后来者会拿到锁冲突而不是覆盖状态：

```text
Error: Error acquiring the state lock
Lock Info:
  ID:        10f5f593-1fbc-1507-bbfe-b5de38ee26d2
  Operation: OperationTypeApply
  Who:       runner@runner
```

两个终端的完整复现脚本是 `tests/state-lock/run-lock-conflict.mjs`，实测日志见
`docs/checks/ac2-lock-conflict.log`（另见 `tests/state-lock/README.md`）。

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
ossutil ls oss://<state_bucket>/envs/dev/terraform.tfstate --all-versions
ossutil cp "oss://<state_bucket>/envs/dev/terraform.tfstate?versionId=<VERSION_ID>" \
  ./rollback/terraform.tfstate
```

**第二步，校验这个版本本身是完整的。** 用 `terraform state` 的只读命令确认序列号和资源数，避免把一个半截状态推回去：

```bash
terraform -chdir=envs/dev state pull > /tmp/state-now.json      # 先备份当前状态
grep -E "\"serial\"|\"lineage\"" ./rollback/terraform.tfstate
```

**第三步，把取回的版本写回桶里，形成一个新的当前版本。** 不要在控制台删除对象，也不要用
「删除所有版本」；写回会新增一个版本，回退本身也可以再回退：

```bash
ossutil cp ./rollback/terraform.tfstate oss://<state_bucket>/envs/dev/terraform.tfstate
```

**第四步，验证。** `serial` 应该比回退前更大（写回是一个新版本），`lineage` 保持不变；
然后跑一次 `make plan ENV=dev`，确认计划里只剩下你要撤掉的那部分差异：

```bash
terraform -chdir=envs/dev init -reconfigure -backend-config=backend.hcl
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
- `.gitignore` 排除 `*.tfstate`、`*.tfstate.*`、`*.tfvars`、`.terraform/`、`plan.out`、`backend.hcl`，
  只放行 `*.tfvars.example` 与 `backend.hcl.example`；
- `bash scripts/check-secrets.sh` 扫描全仓库的 AccessKey / 令牌 / 私钥形态，命中即非 0 退出，可直接接进 CI。

## 9. 实测证据

| 文件 | 内容 |
| --- | --- |
| `docs/checks/ac1-init-validate.log` | `envs/dev` 的 `terraform init -backend=false` 与 `terraform validate`，退出码 0 |
| `docs/checks/ac1-validate-all.log` | 8 个模块 + 3 个环境 + bootstrap 的 init/validate 全量结果 |
| `docs/checks/ac1-variable-validation.log` | 变量校验正负例 12 条 |
| `docs/checks/ac2-lock-conflict.log` | 两终端并发：A 持锁，B 报 `Error acquiring the state lock`，A 释放后 plan 恢复 |
| `docs/checks/ac3-secrets.log` | AccessKey 扫描 0 命中 + `.gitignore` 命中项 |
| `docs/checks/makefile.log` | `make help` / `validate` / `apply` 拒绝（缺 plan.out、plan 过期） |

复跑方式见各日志首行的命令。其中锁冲突用例需要一个 S3 + DynamoDB 兼容的本地 mock，
见 `tests/state-lock/README.md`；它复现的是 Terraform 的加锁协议本身，与 OSS + Tablestore 同构。

## 10. 模块接口

八个模块本单只交付接口，`modules/<name>/README.md` 写明该模块后续要创建的资源与输入输出。
环境目录已经按 `<project_prefix>-<env>-<module>` 的命名和统一 `tags` 调用它们，
后续工单把资源填进 `modules/<name>/main.tf` 即可，不需要改 `envs/`。

## 11. 已知限制

- 交付环境没有云账号，因此 `bootstrap` 与三套环境只做了 `init`（无后端）/ `validate` / 变量校验，
  没有真正 `apply` 到云上；真实资源的创建要在客户账号里执行。
- 三套环境的 `backend.hcl` 只在各自仓库外的本地文件里存在（已 gitignore），首次使用需按第 3 节生成。
- 锁冲突证据是在本地 S3 兼容 mock 上复现的（见第 9 节说明），不是 OSS 上的实时截图。

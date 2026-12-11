# Terraform entrypoints for the three environments.
#   make init ENV=dev BACKEND_CONFIG=../secrets/dev.backend.hcl
#                          - download providers and configure the oss backend
#   make plan ENV=dev      - write envs/dev/plan.out
#   make apply ENV=dev     - apply envs/dev/plan.out (refused when plan.out is missing or stale)
#   make init-offline ENV=dev - provider-only init, for validate/lint without any backend
#   make validate ENV=dev  - terraform validate on envs/dev
#   make fmt               - check formatting of every .tf file
#   make ac1-demo ENV=dev  - real-backend init + validate against the local mock (AC1)
#   make lock-demo         - two-terminal lock conflict against the local mock (AC2)
#
# backend.tf holds an empty "oss" block on purpose: every account-specific value
# comes from BACKEND_CONFIG, so no bucket name, endpoint or account id is stored
# in the repository. Template: docs/backend-config.example.hcl.

ENV ?= dev
TF ?= terraform
TF_FLAGS ?= -no-color
BACKEND_CONFIG ?=

ENV_DIR := envs/$(ENV)
PLAN_FILE := $(ENV_DIR)/plan.out
TF_SOURCES := $(wildcard $(ENV_DIR)/*.tf) $(wildcard $(ENV_DIR)/*.tfvars) Makefile

.PHONY: help init init-offline validate fmt plan apply output lock-demo ac1-demo

help:
	@echo "Targets: init init-offline validate fmt plan apply output ac1-demo lock-demo  (ENV=dev|test|prod)"
	@echo "init/plan need BACKEND_CONFIG=<file>, see docs/backend-config.example.hcl"
	@echo "ac1-demo/lock-demo need terraform + python (moto) locally, no cloud account"

# No backend config means no bucket, no endpoint, no lock table: refuse instead
# of letting terraform fall back to a local state file that nobody would notice.
init:
	@test -n "$(BACKEND_CONFIG)" || { echo "init refused: BACKEND_CONFIG is empty."; echo "Run: make init ENV=$(ENV) BACKEND_CONFIG=../secrets/$(ENV).backend.hcl"; exit 1; }
	$(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -backend-config=$(BACKEND_CONFIG)

init-offline:
	$(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -backend=false

validate: init-offline
	$(TF) -chdir=$(ENV_DIR) validate $(TF_FLAGS)

fmt:
	$(TF) fmt $(TF_FLAGS) -recursive -check -diff

# Offline demos: same backend type and same Terraform commands as production,
# only the endpoints point at local mocks. Neither target downloads anything
# beyond the provider already cached by init; see docs/terraformrc.mirror.example.
ac1-demo:
	bash tests/state-lock/run-ac1-init-validate.sh

lock-demo:
	bash tests/state-lock/run-offline.sh

plan: init
	$(TF) -chdir=$(ENV_DIR) plan $(TF_FLAGS) -input=false -lock-timeout=0s -out=plan.out

# apply only ever runs a reviewed plan file; it never re-plans implicitly.
ifndef PLAN_EXISTS_CHECKED
ifeq ($(wildcard $(PLAN_FILE)),)
apply:
	@echo "apply refused: $(PLAN_FILE) is missing."
	@echo "Run: make plan ENV=$(ENV)"
	@exit 1
else
apply: $(PLAN_FILE)
	$(TF) -chdir=$(ENV_DIR) apply $(TF_FLAGS) -input=false plan.out

$(PLAN_FILE): $(TF_SOURCES)
	@echo "apply refused: $(PLAN_FILE) is older than the newest .tf/.tfvars change in $(ENV_DIR)."
	@echo "Run: make plan ENV=$(ENV)"
	@exit 1
endif
endif

output:
	$(TF) -chdir=$(ENV_DIR) output $(TF_FLAGS)

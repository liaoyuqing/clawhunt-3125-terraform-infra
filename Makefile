# Terraform entrypoints for the three environments.
#   make init ENV=dev      - download providers and configure the remote backend
#   make plan ENV=dev      - write envs/dev/plan.out
#   make apply ENV=dev     - apply envs/dev/plan.out (refused when plan.out is missing or stale)
#   make init-offline ENV=dev - provider-only init, for validate/lint without cloud credentials
#   make validate ENV=dev  - terraform validate on envs/dev
#   make fmt               - check formatting of every .tf file

ENV ?= dev
TF ?= terraform
TF_FLAGS ?= -no-color
BACKEND_CONFIG ?= backend.hcl

ENV_DIR := envs/$(ENV)
PLAN_FILE := $(ENV_DIR)/plan.out
TF_SOURCES := $(wildcard $(ENV_DIR)/*.tf) $(wildcard $(ENV_DIR)/*.tfvars) Makefile

.PHONY: help init init-offline validate fmt plan apply output

help:
	@echo "Targets: init init-offline validate fmt plan apply output  (ENV=dev|test|prod)"

init:
	$(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -backend-config=$(BACKEND_CONFIG)

init-offline:
	$(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -backend=false

validate: init-offline
	$(TF) -chdir=$(ENV_DIR) validate $(TF_FLAGS)

fmt:
	$(TF) fmt $(TF_FLAGS) -recursive -check -diff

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

# Terraform entrypoints for the three environments.
#
#   make backend-config ENV=dev  - create ../secrets/dev.backend.hcl (relative to
#                                envs/dev, i.e. repo/secrets/) from the template when
#                                it is missing, and print what to fill in
#   make init ENV=dev            - download providers and configure the oss backend;
#                                reads BACKEND_CONFIG (default ../secrets/<ENV>.backend.hcl)
#   make plan ENV=dev            - init, then write envs/dev/plan.out
#   make apply ENV=dev           - apply envs/dev/plan.out (refused when missing or stale)
#   make init-offline ENV=dev    - provider-only init, for validate/lint without any backend
#   make validate ENV=dev        - terraform validate on envs/dev
#   make fmt                     - check formatting of every .tf file
#   make ac1-demo ENV=dev        - real-backend init + validate against the local mock (AC1)
#   make lock-demo               - two-terminal lock conflict against the local mock (AC2)
#
# backend.tf holds an empty "oss" block on purpose: every account-specific value
# comes from BACKEND_CONFIG, so no bucket name, endpoint or account id is stored
# in the repository. Template: docs/backend-config.example.hcl.

ENV ?= dev
TF ?= terraform
TF_FLAGS ?= -no-color
# BACKEND_CONFIG is a repository-root-relative path (or an absolute path). The
# init recipe rewrites it to the matching ../ path for terraform -chdir=envs/<env>.
BACKEND_CONFIG ?= secrets/$(ENV).backend.hcl

ENV_DIR := envs/$(ENV)
PLAN_FILE := $(ENV_DIR)/plan.out
TF_SOURCES := $(wildcard $(ENV_DIR)/*.tf) $(wildcard $(ENV_DIR)/*.tfvars) Makefile

.PHONY: help backend-config init init-offline validate fmt plan apply output lock-demo ac1-demo

help:
	@echo "Targets: backend-config init init-offline validate fmt plan apply output ac1-demo lock-demo  (ENV=dev|test|prod)"
	@echo "init/plan use BACKEND_CONFIG (default secrets/<env>.backend.hcl at the repository root; template docs/backend-config.example.hcl)"
	@echo "ac1-demo/lock-demo need terraform + python (moto) locally, no cloud account"

# Created only when the file is missing, and never with invented values: the copy
# still contains REPLACE_ME, so init refuses until they are filled in (or the file
# is replaced by bootstrap's backend_config_file output).
backend-config:
	@target='$(BACKEND_CONFIG)'; \
	if [ -f "$$target" ]; then \
	  echo "backend config already present: $(BACKEND_CONFIG)"; \
	else \
	  mkdir -p "$$(dirname "$$target")"; \
	  cp docs/backend-config.example.hcl "$$target"; \
	  echo "created $(BACKEND_CONFIG) from docs/backend-config.example.hcl"; \
	  echo "fill in every REPLACE_ME value (bucket, region, OSS endpoint, tablestore endpoint and table), then:"; \
	  echo "  make init ENV=$(ENV)"; \
	fi

# The backend config lives at the repository root (or wherever BACKEND_CONFIG
# points); terraform -chdir=envs/<env> needs the path relative to that directory,
# hence the ../../ prefix for repository-root-relative values.
init: backend-config
	@target='$(BACKEND_CONFIG)'; \
	if grep -q REPLACE_ME "$$target" 2>/dev/null; then \
	  echo "init refused: $(BACKEND_CONFIG) still contains REPLACE_ME values."; \
	  echo "Edit the file (or copy bootstrap's backend_config_file output there), then re-run make init ENV=$(ENV)."; \
	  exit 1; \
	fi
	@case "$(BACKEND_CONFIG)" in \
	  /*|[A-Za-z]:*) arg="$(BACKEND_CONFIG)" ;; \
	  *) arg="../../$(BACKEND_CONFIG)" ;; \
	esac; \
	log="$$(mktemp)"; \
	echo "init attempt 1: $(TF) -chdir=$(ENV_DIR) init -input=false -backend-config=$(BACKEND_CONFIG)"; \
	$(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -backend-config="$$arg" >"$$log" 2>&1; \
	rc=$$?; cat "$$log"; \
	if [ "$$rc" -eq 0 ]; then \
	  echo "init branch: first attempt succeeded (exit 0)"; rm -f "$$log"; exit 0; \
	fi; \
	if grep -qE 'Backend initialization required|Backend configuration changed|backend configuration has changed|reconfiguration|already initialized' "$$log"; then \
	  echo "init branch: $(ENV_DIR)/.terraform already points at a backend; retrying once with -reconfigure"; \
	  $(TF) -chdir=$(ENV_DIR) init $(TF_FLAGS) -input=false -reconfigure -backend-config="$$arg"; \
	  rc2=$$?; rm -f "$$log"; \
	  echo "init branch: -reconfigure attempt finished with exit $$rc2"; \
	  exit $$rc2; \
	fi; \
	echo "init branch: first attempt failed for an unrelated reason (exit $$rc), no retry"; \
	rm -f "$$log"; exit $$rc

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

# plan initialises the backend first, so a fresh clone needs no extra step:
# make plan ENV=dev works as soon as the backend config file exists.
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

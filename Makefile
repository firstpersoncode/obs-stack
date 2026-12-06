SHELL := /bin/bash
.DEFAULT_GOAL := help

ENV ?= dev
ENV_FILE ?=
APP_ROOTS := apps/manager apps/worker

ifeq ($(ENV),dev)
  ENV_FILE_EFFECTIVE := $(if $(strip $(ENV_FILE)),$(ENV_FILE),.env)
  STACK_FILE := infra/stack.dev.yml
  SERVICE_STACKS := $(foreach root,$(APP_ROOTS),$(wildcard $(root)/*/dev/stack.yml) $(wildcard $(root)/*/dev/config.yml))
  PROFILE_NOTE := dev (infra/stack.dev.yml + per-app stacks/configs)
else ifeq ($(ENV),prod)
  ENV_FILE_EFFECTIVE := $(ENV_FILE)
  STACK_FILE := infra/stack.prod.yml
  SERVICE_STACKS := $(foreach root,$(APP_ROOTS),$(wildcard $(root)/*/prod/stack.yml) $(wildcard $(root)/*/prod/config.yml))
  PROFILE_NOTE := prod (infra/stack.prod.yml + per-app stacks/configs)
else
  $(error Invalid ENV='$(ENV)'. Use ENV=dev or ENV=prod)
endif

STACK_NAME ?= obs-stack

LAB_STACK ?= obs-lab
LAB_ENV ?= dev
LAB_WORKER ?= obs-worker
LAB_BACKEND ?= auto
LAB_MANAGER ?= local
DOCKER_VERSION ?= 29.4.0
LAB_ENV_FILE ?= .lab/$(LAB_STACK).env
LAB_HEALTH_TIMEOUT ?= 300
LAB_REUSE_ENV ?= 1
LAB_FRESH_ENV ?= 0
LAB_ALLOW_DOCKER_SKEW ?= 0
LAB_ALLOW_LOW_MEMORY ?= 0
LAB_SKIP_PREFLIGHT ?= 0
LAB_HTTP_PORT ?= 8080
LAB_CLEAN_VOLUMES ?= 1
LAB_KEEP_VOLUMES ?= 0

.PHONY: help up down ps logs config init bootstrap \
	lab-up lab-down lab-preflight lab-pin lab-status lab-bootstrap lab-logs lab-fresh-env

help:
	@echo "obs-stack entrypoint (Docker Swarm)"
	@echo ""
	@echo "Usage:"
	@echo "  make up [ENV=dev|prod] [ENV_FILE=path]     Deploy stack via Swarm"
	@echo "  make down [ENV=dev|prod]                   Remove stack"
	@echo "  make ps [ENV=dev|prod]                    Show stack services"
	@echo "  make logs [ENV=dev|prod]                  Show service logs"
	@echo "  make config [ENV=dev|prod] [ENV_FILE=path] Validate stack config"
	@echo "  make init                                 Initialize Swarm (once)"
	@echo "  make bootstrap [ENV_FILE=path]             One-shot Redash DB init"
	@echo ""
	@echo "Defaults:"
	@echo "  ENV=dev"
	@echo "  dev ENV_FILE=.env"
	@echo "  prod ENV_FILE is required (must be outside repo)"
	@echo ""
	@echo "Examples:"
	@echo "  make up"
	@echo "  make up ENV=dev"
	@echo "  make config ENV=prod ENV_FILE=/secure/path/obs-stack.env"
	@echo "  make up ENV=prod ENV_FILE=/secure/path/obs-stack.env"
	@echo "  make down ENV=prod ENV_FILE=/secure/path/obs-stack.env"

_check-env:
	@if [ "$(ENV)" = "prod" ] && [ -z "$(strip $(ENV_FILE_EFFECTIVE))" ]; then \
		echo "ERROR: ENV=prod requires ENV_FILE=/path/to/env (real secrets, outside repo)." >&2; \
		echo "Hint: cp .env.example /secure/path/obs-stack.env && chmod 600 /secure/path/obs-stack.env" >&2; \
		exit 2; \
	fi
	@if [ ! -f "$(ENV_FILE_EFFECTIVE)" ]; then \
		echo "ERROR: env file not found: $(ENV_FILE_EFFECTIVE)" >&2; \
		if [ "$(ENV)" = "dev" ]; then \
			echo "Hint: cp .env.example .env" >&2; \
		else \
			echo "Hint: pass a real env file path via ENV_FILE=..." >&2; \
		fi; \
		exit 2; \
	fi
	@echo "==> ENV=$(ENV) ($(PROFILE_NOTE))"
	@echo "==> ENV_FILE=$(ENV_FILE_EFFECTIVE)"

up: _check-env
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && \
	STACK_ROOT=$(CURDIR) OBS_ENV=$(ENV) docker stack deploy --prune --resolve-image always \
	  -c $(STACK_FILE) $(foreach f,$(SERVICE_STACKS),-c $(f)) $(STACK_NAME)
	@echo "==> Stack deployed. Run: make bootstrap ENV_FILE=$(ENV_FILE_EFFECTIVE)  (first deploy only)"

down:
	docker stack rm $(STACK_NAME)
	@echo "==> Stack removal requested. Volumes preserved."

ps:
	docker stack services $(STACK_NAME)
	@echo "---"
	docker stack ps $(STACK_NAME) --no-trunc

logs:
	@echo "Usage: docker service logs -f --tail=100 $(STACK_NAME)_<service>"

config: _check-env
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && \
	STACK_ROOT=$(CURDIR) OBS_ENV=$(ENV) docker stack config -c $(STACK_FILE) $(foreach f,$(SERVICE_STACKS),-c $(f))

init:
	docker swarm init || true
	@echo "==> Swarm initialized (or already active). For workers: docker swarm join-token worker"

bootstrap: _check-env
	@echo "==> Running one-shot Redash DB init on swarm network (idempotent)"
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && \
	NET=$$(docker network ls --filter name=$(STACK_NAME)_obs -q | head -1) && \
	if [ -z "$$NET" ]; then echo "ERROR: network $(STACK_NAME)_obs not found. Run make up first." >&2; exit 2; fi && \
	docker run --rm --network $$NET \
	  -e REDASH_LOG_LEVEL=INFO \
	  -e REDASH_REDIS_URL=redis://redis:6379/0 \
	  -e REDASH_DATABASE_URL="postgresql://redash:$${REDASH_DB_PASSWORD}@postgres:5432/redash" \
	  -e REDASH_SECRET_KEY="$${REDASH_SECRET_KEY:-change_me}" \
	  -e REDASH_COOKIE_SECRET="$${REDASH_COOKIE_SECRET:-change_me}" \
	  redash/redash:26.9.0 create_db || true
	@echo "==> Bootstrap done (errors above are expected if DB already initialized)."

# ---------------------------------------------------------------- E1 lab harness
# These targets orchestrate the canonical stack with a separate lab stack name,
# generated env, preflight, and teardown. They do not change stack semantics and
# do not implement E2's bootstrap/nginx fixes.
lab-up:
	@LAB_STACK=$(LAB_STACK) LAB_ENV=$(LAB_ENV) LAB_WORKER=$(LAB_WORKER) LAB_BACKEND=$(LAB_BACKEND) \
		LAB_MANAGER=$(LAB_MANAGER) DOCKER_VERSION=$(DOCKER_VERSION) LAB_ENV_FILE=$(LAB_ENV_FILE) \
		LAB_HEALTH_TIMEOUT=$(LAB_HEALTH_TIMEOUT) LAB_REUSE_ENV=$(LAB_REUSE_ENV) LAB_FRESH_ENV=$(LAB_FRESH_ENV) \
		LAB_HTTP_PORT=$(LAB_HTTP_PORT) LAB_ALLOW_DOCKER_SKEW=$(LAB_ALLOW_DOCKER_SKEW) LAB_ALLOW_LOW_MEMORY=$(LAB_ALLOW_LOW_MEMORY) \
		LAB_SKIP_PREFLIGHT=$(LAB_SKIP_PREFLIGHT) infra/lab/up.sh

lab-down:
	@LAB_STACK=$(LAB_STACK) LAB_ENV_FILE=$(LAB_ENV_FILE) LAB_CLEAN_VOLUMES=$(LAB_CLEAN_VOLUMES) \
		LAB_KEEP_VOLUMES=$(LAB_KEEP_VOLUMES) LAB_KEEP_ENV=${LAB_KEEP_ENV:-0} infra/lab/down.sh

lab-preflight:
	@mkdir -p .lab; if [ ! -f "$(LAB_ENV_FILE)" ]; then LAB_REUSE_ENV=0 infra/lab/genenv.sh; fi
	@LAB_STACK=$(LAB_STACK) LAB_ENV=$(LAB_ENV) LAB_WORKER=$(LAB_WORKER) LAB_BACKEND=$(LAB_BACKEND) \
		LAB_MANAGER=$(LAB_MANAGER) DOCKER_VERSION=$(DOCKER_VERSION) LAB_ENV_FILE=$(LAB_ENV_FILE) \
		LAB_HTTP_PORT=$(LAB_HTTP_PORT) LAB_ALLOW_DOCKER_SKEW=$(LAB_ALLOW_DOCKER_SKEW) \
		LAB_ALLOW_LOW_MEMORY=$(LAB_ALLOW_LOW_MEMORY) \
		infra/lab/preflight.sh

lab-pin:
	@DOCKER_VERSION=$(DOCKER_VERSION) infra/lab/pin-docker.sh

lab-status:
	@LAB_STACK=$(LAB_STACK) LAB_ENV_FILE=$(LAB_ENV_FILE) LAB_HEALTH_URL=$(LAB_HEALTH_URL) LAB_HTTP_PORT=$(LAB_HTTP_PORT) infra/lab/status.sh

lab-bootstrap:
	@STACK_NAME=$(LAB_STACK) make bootstrap ENV=$(LAB_ENV) ENV_FILE=$(LAB_ENV_FILE)

lab-logs:
	@docker service logs -f --tail=100 $(LAB_STACK)_$(SERVICE)

lab-fresh-env:
	@rm -f $(LAB_ENV_FILE)
	@echo "removed $(LAB_ENV_FILE); the next 'make lab-up' generates synthetic secrets"

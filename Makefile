SHELL := /bin/bash
.DEFAULT_GOAL := help

ENV ?= dev
ENV_FILE ?=
ARGS ?=

ifeq ($(ENV),dev)
  ENV_FILE_EFFECTIVE := $(if $(strip $(ENV_FILE)),$(ENV_FILE),.env)
  STACK_FILE := deploy/dev/stack.yml
  PROFILE_NOTE := dev (deploy/dev/stack.yml)
else ifeq ($(ENV),prod)
  ENV_FILE_EFFECTIVE := $(ENV_FILE)
  STACK_FILE := deploy/prod/stack.yml
  PROFILE_NOTE := prod (deploy/prod/stack.yml)
else
  $(error Invalid ENV='$(ENV)'. Use ENV=dev or ENV=prod)
endif

STACK_NAME ?= obs-stack

.PHONY: help up down ps logs config swarm-init swarm-bootstrap swarm-down

help:
	@echo "obs-stack entrypoint (Docker Swarm)"
	@echo ""
	@echo "Usage:"
	@echo "  make up [ENV=dev|prod] [ENV_FILE=path]     Deploy stack via Swarm"
	@echo "  make down [ENV=dev|prod]                   Remove stack"
	@echo "  make ps [ENV=dev|prod]                    Show stack services"
	@echo "  make logs [ENV=dev|prod]                  Show service logs"
	@echo "  make config [ENV=dev|prod] [ENV_FILE=path] Validate stack config"
	@echo "  make swarm-init                           Initialize Swarm (once)"
	@echo "  make swarm-bootstrap [ENV_FILE=path]      One-shot Redash DB init"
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
	STACK_ROOT=$(CURDIR) docker stack deploy --prune --resolve-image always -c $(STACK_FILE) $(STACK_NAME)
	@echo "==> Stack deployed. Run: make swarm-bootstrap ENV_FILE=$(ENV_FILE_EFFECTIVE)  (first deploy only)"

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
	STACK_ROOT=$(CURDIR) docker stack config -c $(STACK_FILE)

swarm-init:
	docker swarm init || true
	@echo "==> Swarm initialized (or already active). For workers: docker swarm join-token worker"

swarm-bootstrap: _check-env
	@echo "==> Running one-shot Redash DB init on swarm network (idempotent)"
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && \
	NET=$$(docker network ls --filter name=$(STACK_NAME)_obs -q | head -1) && \
	if [ -z "$$NET" ]; then echo "ERROR: network $(STACK_NAME)_obs not found. Run make up first." >&2; exit 2; fi && \
	docker run --rm --network $$NET \
	  -e REDASH_LOG_LEVEL=INFO \
	  -e REDASH_REDIS_URL=redis://redis:6379/0 \
	  -e REDASH_DATABASE_URL="postgresql://$${REDASH_DB_USER:-redash}@$${REDASH_DB_PASSWORD:-change_me}@postgres:5432/$${REDASH_DB_NAME:-redash}" \
	  -e REDASH_SECRET_KEY="$${REDASH_SECRET_KEY:-change_me}" \
	  -e REDASH_COOKIE_SECRET="$${REDASH_COOKIE_SECRET:-change_me}" \
	  redash/redash:26.9.0 create_db || true
	@echo "==> Bootstrap done (errors above are expected if DB already initialized)."

swarm-down:
	docker stack rm $(STACK_NAME)
	@echo "==> Stack removal requested. Volumes preserved."

swarm-ps:
	docker stack services $(STACK_NAME)
	@echo "---"
	docker stack ps $(STACK_NAME) --no-trunc

swarm-logs:
	@echo "Usage: docker service logs -f --tail=100 $(STACK_NAME)_<service>"
	@docker stack services $(STACK_NAME) --format '{{.Name}}'

SHELL := /bin/bash
.DEFAULT_GOAL := help

ENV ?= dev
ENV_FILE ?=
ARGS ?=

ifeq ($(ENV),dev)
  ENV_FILE_EFFECTIVE := $(if $(strip $(ENV_FILE)),$(ENV_FILE),.env)
  COMPOSE_FILES := -f compose.yaml -f deploy/dev/compose.yaml
  PROFILE_NOTE := dev (compose.yaml + deploy/dev/compose.yaml)
else ifeq ($(ENV),prod)
  ENV_FILE_EFFECTIVE := $(ENV_FILE)
  COMPOSE_FILES := -f compose.yaml -f deploy/prod/compose.yaml
  PROFILE_NOTE := prod (compose.yaml + deploy/prod/compose.yaml)
else
  $(error Invalid ENV='$(ENV)'. Use ENV=dev or ENV=prod)
endif

COMPOSE := docker compose --env-file $(ENV_FILE_EFFECTIVE) $(COMPOSE_FILES)
STACK_ROOT ?= $(CURDIR)
SWARM_STACK ?= obs-stack
SWARM_FILES := -c deploy/swarm/stack.yml

.PHONY: help up down ps logs config compose _check-env swarm-init swarm-config swarm-up swarm-bootstrap swarm-down swarm-ps swarm-logs

help:
	@echo "obs-stack compose entrypoint"
	@echo ""
	@echo "Usage:"
	@echo "  make up [ENV=dev|prod] [ENV_FILE=path] [ARGS=\"...\"]"
	@echo "  make down|ps|logs|config [ENV=dev|prod] [ENV_FILE=path] [ARGS=\"...\"]"
	@echo "  make compose [ENV=dev|prod] [ENV_FILE=path] ARGS=\"<docker compose args>\""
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
	@echo "  make compose ENV=dev ARGS=\"logs -f nginx\""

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
	$(COMPOSE) up -d $(ARGS)

down: _check-env
	$(COMPOSE) down $(ARGS)

ps: _check-env
	$(COMPOSE) ps $(ARGS)

logs: _check-env
	$(COMPOSE) logs -f --tail=100 $(ARGS)

config: _check-env
	$(COMPOSE) config $(ARGS)

compose: _check-env
	$(COMPOSE) $(ARGS)

swarm-init:
	docker swarm init || true
	@echo "==> Swarm initialized (or already active). For workers: docker swarm join-token worker"

swarm-config: _check-env
	@echo "==> Rendering Swarm stack config (STACK_ROOT=$(STACK_ROOT))"
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && STACK_ROOT=$(STACK_ROOT) docker stack config $(SWARM_FILES)

swarm-up: _check-env
	@echo "==> Deploying Swarm stack '$(SWARM_STACK)' (STACK_ROOT=$(STACK_ROOT))"
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && STACK_ROOT=$(STACK_ROOT) docker stack deploy --prune --resolve-image always $(SWARM_FILES) $(SWARM_STACK)
	@echo "==> Stack submitted. Run: make swarm-bootstrap ENV_FILE=$(ENV_FILE_EFFECTIVE)  (first deploy only, idempotent)"
	@echo "==> Check: make swarm-ps"

swarm-bootstrap: _check-env
	@echo "==> Running one-shot Redash DB init on swarm network (idempotent)"
	@set -a && . $(ENV_FILE_EFFECTIVE) && set +a && \
	NET=$$(docker network ls --filter name=$(SWARM_STACK)_obs -q | head -1) && \
	if [ -z "$$NET" ]; then echo "ERROR: network $(SWARM_STACK)_obs not found. Run make swarm-up first." >&2; exit 2; fi && \
	docker run --rm --network $$NET \
	  -e REDASH_LOG_LEVEL=INFO \
	  -e REDASH_REDIS_URL=redis://redis:6379/0 \
	  -e REDASH_DATABASE_URL="postgresql://$${REDASH_DB_USER:-redash}:$${REDASH_DB_PASSWORD:-change_me}@postgres:5432/$${REDASH_DB_NAME:-redash}" \
	  -e REDASH_SECRET_KEY="$${REDASH_SECRET_KEY:-change_me}" \
	  -e REDASH_COOKIE_SECRET="$${REDASH_COOKIE_SECRET:-change_me}" \
	  redash/redash:26.9.0 create_db || true
	@echo "==> Bootstrap done (errors above are expected if DB already initialized)."

swarm-down:
	docker stack rm $(SWARM_STACK)
	@echo "==> Stack removal requested. Volumes preserved."

swarm-ps:
	docker stack services $(SWARM_STACK)
	@echo "---"
	docker stack ps $(SWARM_STACK) --no-trunc

swarm-logs:
	@echo "Usage: docker service logs -f --tail=100 $(SWARM_STACK)_<service>"
	@docker stack services $(SWARM_STACK) --format '{{.Name}}'

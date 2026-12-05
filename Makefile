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

.PHONY: help up down ps logs config compose _check-env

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

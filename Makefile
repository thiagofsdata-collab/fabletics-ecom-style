# =============================================================================
# Fabletics BA Portfolio — project Makefile
# =============================================================================
# Quick reference:
#   make up        - start postgres
#   make down      - stop postgres (data preserved)
#   make destroy   - stop postgres AND delete data volume
#   make ddl       - apply all DDL in order
#   make psql      - open a psql shell against the running postgres
#   make seed      - run synthetic data generator (Phase 3, not yet implemented)
#   make check     - run data quality summary view
# =============================================================================

SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.DEFAULT_GOAL := help

# Load .env if it exists
ifneq (,$(wildcard .env))
include .env
export
endif

POSTGRES_USER ?= analyst
POSTGRES_PASSWORD ?= analyst
POSTGRES_DB ?= fabletics_ba
POSTGRES_PORT ?= 5432
POSTGRES_HOST ?= localhost
COMPOSE_FILE := docker/docker-compose.yml

# ANSI color helpers
GREEN  := \033[0;32m
YELLOW := \033[0;33m
RESET  := \033[0m

.PHONY: help up down destroy ps logs ddl psql seed check clean

help:
	@echo "Targets:"
	@echo "  up       - start postgres container"
	@echo "  down     - stop container (volume preserved)"
	@echo "  destroy  - stop container AND delete data volume"
	@echo "  ps       - show container status"
	@echo "  logs     - tail postgres logs"
	@echo "  ddl      - apply all DDL files in order"
	@echo "  psql     - open psql shell"
	@echo "  seed     - generate synthetic data (Phase 3)"
	@echo "  check    - run data quality summary"

up:
	@printf "$(GREEN)Starting postgres...$(RESET)\n"
	docker compose -f $(COMPOSE_FILE) up -d
	@printf "$(GREEN)Waiting for healthcheck...$(RESET)\n"
	@until docker compose -f $(COMPOSE_FILE) ps --format json postgres | grep -q '"Health":"healthy"'; do \
		sleep 1; \
	done
	@printf "$(GREEN)Postgres ready on port $(POSTGRES_PORT)$(RESET)\n"

down:
	docker compose -f $(COMPOSE_FILE) down

destroy:
	@printf "$(YELLOW)Removing container AND data volume...$(RESET)\n"
	docker compose -f $(COMPOSE_FILE) down -v

ps:
	docker compose -f $(COMPOSE_FILE) ps

logs:
	docker compose -f $(COMPOSE_FILE) logs -f --tail=100 postgres

ddl: up
	@printf "$(GREEN)Applying DDL...$(RESET)\n"
	@for f in sql/ddl/*.sql; do \
		printf "  -> $$f\n"; \
		PGPASSWORD=$(POSTGRES_PASSWORD) psql \
			-h $(POSTGRES_HOST) -p $(POSTGRES_PORT) \
			-U $(POSTGRES_USER) -d $(POSTGRES_DB) \
			-v ON_ERROR_STOP=1 -q -f $$f; \
	done
	@printf "$(GREEN)DDL applied.$(RESET)\n"

psql: up
	PGPASSWORD=$(POSTGRES_PASSWORD) psql \
		-h $(POSTGRES_HOST) -p $(POSTGRES_PORT) \
		-U $(POSTGRES_USER) -d $(POSTGRES_DB)

seed: up
	@printf "$(GREEN)Generating synthetic data...$(RESET)\n"
	python scripts/generate_data.py

check: up
	PGPASSWORD=$(POSTGRES_PASSWORD) psql \
		-h $(POSTGRES_HOST) -p $(POSTGRES_PORT) \
		-U $(POSTGRES_USER) -d $(POSTGRES_DB) \
		-c "SELECT * FROM analytics.data_quality_summary;"

clean:
	rm -rf data/raw/*.csv
	find . -type d -name __pycache__ -exec rm -rf {} +

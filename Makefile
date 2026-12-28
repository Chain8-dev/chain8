# SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
# SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
# SPDX-FileCopyrightText: Copyright Contributors to the Chain8
# SPDX-License-Identifier: Apache-2.0

# Makefile - chain8/ vertical group (the bank8/wallet8 pattern).
#
# Group build in DAG order: the chain8-sdk facade first, then the
# services. NO docker-compose here - the platform group (../sentin8/)
# owns the dev infra (PostgreSQL 18 + Valkey); this vertical's services
# consume it over localhost. Each child repo is independent; its own
# `cargo build` is self-sufficient - this file is convenience.

SHELL := /bin/bash
CARGO ?= cargo

# Build identity stamps: the stamps ride the SAME shell line as the cargo
# command (make runs each recipe line in its own shell).
stamp_env = SENTIN8_BUILD_PROFILE=$(if $(RELEASE),release,debug) \
	SENTIN8_GIT_SHA=$$(git rev-parse --short HEAD 2>/dev/null)

# The sqlx checked macros build against the COMMITTED .sqlx offline
# caches (group builds run SQLX_OFFLINE=true; regenerate with a repo's
# sqlx-prepare target against the live dev DB).
sqlx_env = set -a; [ -f ../.env ] && . ../.env; set +a; export SQLX_OFFLINE=true;

SERVICES := node issuer reserve regulatory
SDK_DIR := chain8-sdk
APPS := admin

.PHONY: help build build-sdk build-services build-apps test test-sdk clean status enroll $(addprefix test-,$(SERVICES))

help: ## Show this help
	@echo "chain8/ vertical group"
	@grep -E '^[a-z-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

build: build-sdk build-services ## Build the group in DAG order

build-sdk: ## Build the chain8 facade workspace (services depend on this)
	@cd $(SDK_DIR) && $(stamp_env) $(CARGO) build

build-services: build-sdk ## Build every chain8 service repo (offline - the .sqlx cache)
	@for s in $(SERVICES); do \
		echo "=== chain8-$$s ==="; \
		(cd chain8-$$s && $(sqlx_env) $(stamp_env) $(CARGO) build) || exit 1; \
	done

# Each app repo's own `make build` is the build path (version-stamped web bundle
# in build/web, which the app's enrollment points at). The shared sentin8-flutter
# SDK is a path dependency - check it is present first, or every app fails with
# the same opaque pub error.
build-apps: ## Build every Flutter web app (needs ../sentin8/sentin8-flutter)
	@test -d ../sentin8/sentin8-flutter || { \
	        echo "ERROR: ../sentin8/sentin8-flutter missing - clone the platform group" >&2; \
	        exit 1; \
	}
	@for a in $(APPS); do \
	        echo "=== chain8-$$a ==="; \
	        $(MAKE) --no-print-directory -C chain8-$$a build || exit 1; \
	done

test-sdk: ## Verify the signed client contracts
	@cd $(SDK_DIR) && $(stamp_env) $(CARGO) test || exit 1

.PHONY: test-journal
test-journal: ## Test isolation and restart recovery in a disposable database
	@set -euo pipefail; \
	helpers="$$(realpath ../sentin8/sentin8-cli/src/migrations/public_helpers.sql)"; \
	cd $(SDK_DIR); \
	binary="$$( $(stamp_env) $(CARGO) test --test journal --no-run --message-format=json-render-diagnostics | jq -er 'select(.reason=="compiler-artifact" and .target.name=="journal" and .executable!=null) | .executable')"; \
	test -x "$$binary"; \
	docker run --rm --pull=never --network none --user postgres \
		--mount "type=bind,src=$$helpers,dst=/tmp/helpers.sql,readonly" \
		--mount "type=bind,src=$$binary,dst=/tmp/journal-test,readonly" \
		--env CHAIN8_DISPOSABLE_DB=journal-test --entrypoint bash pgvector/pgvector:pg18-trixie -ec '\
		initdb -D /tmp/cluster -A trust >/dev/null; \
		pg_ctl -D /tmp/cluster -o "-c listen_addresses= -k /var/run/postgresql" -w start; \
		createdb chain8_journal_test; \
		psql -Xq -v ON_ERROR_STOP=1 -d chain8_journal_test -f /tmp/helpers.sql; \
		/tmp/journal-test --ignored --exact isolated_journal; \
		pg_ctl -D /tmp/cluster -w stop'

$(addprefix test-,$(SERVICES)): test-%:
	@cd chain8-$* && { $(sqlx_env) $(stamp_env) $(CARGO) test; }

test: test-sdk $(addprefix test-,$(SERVICES)) ## Test the SDK and every service

clean: ## Clean every child repo (target/, build artifacts)
	@for d in $(SDK_DIR) $(patsubst %,chain8-%,$(SERVICES)); do \
		[ -e "$$d" ] || continue; \
		(cd $$d && $(CARGO) clean 2>/dev/null) || true; \
	done
	@for a in $(APPS); do \
		[ -f "chain8-$$a/Makefile" ] || continue; \
		$(MAKE) --no-print-directory -C chain8-$$a clean || exit 1; \
	done

status: ## Per-repo HEADs
	@for d in */; do \
		[ -d "$$d/.git" ] || continue; \
		printf "%-28s %s\n" "$${d%/}" "$$(git -C "$$d" rev-parse --short HEAD 2>/dev/null)"; \
	done

enroll: ## Enroll every chain8 repo (composable registration)
	cd ../sentin8/sentin8-cli && $(stamp_env) $(CARGO) run --bin sentin8-cli -- vertical enroll \
                $(patsubst %,../../chain8/chain8-%,$(SERVICES)) \
                $(patsubst %,../../chain8/chain8-%,$(APPS))

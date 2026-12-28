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

SPACE := $(empty) $(empty)
COMMA := ,

.PHONY: help build build-sdk build-services build-apps test test-sdk clean status enroll start stop e2e test-e2e $(addprefix test-,$(SERVICES))

help: ## Show this help
	@echo "chain8/ vertical group"
	@grep -E '^[a-z-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

build: build-sdk build-services ## Build the group in DAG order

build-sdk: ## Build the chain8 facade workspace (services depend on this)
	@cd $(SDK_DIR) && $(sqlx_env) $(stamp_env) $(CARGO) build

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

e2e: ## Run the end-to-end suite (needs a booted fleet + SENTIN8_DOMAIN)
        @test -d chain8-e2e || { \
                echo "ERROR: chain8-e2e missing - clone the vertical repo" >&2; \
                exit 1; \
        }
        @$(MAKE) --no-print-directory -C chain8-e2e test

test-e2e: e2e ## Alias for e2e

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

# -- Fleet run (RS §4.5.2 -- the three-level rule) -------------------------
# This group's fleet scope: `make start` boots ONLY the platform base + THIS
# vertical -- the SENTIN8_SERVICES boot pin when captain is down, the
# idempotent `captain start <types>` API form when it is up. The platform
# base is the minimal plane a vertical's services call at boot (acme cert
# mints, auth identity, proxy ingress, bus events, sys registration, bff
# tokens, web apps); everything else fails open (RS §5.1). The catalog stays
# the FULL union -- other groups join the running fleet via their own group
# start; `make stop` here stops only this group's instances (the captain and
# the platform stay up).
SERVICE_TYPES := $(patsubst %,chain8:%,$(SERVICES))
SERVICE_TYPES_COMMA := $(subst $(SPACE),$(COMMA),$(SERVICE_TYPES))
PLATFORM_BASE := sentin8:acme,sentin8:auth,sentin8:proxy,sentin8:bus,sentin8:sys,sentin8:bff,sentin8:web
GROUP_SCOPE := $(PLATFORM_BASE)$(COMMA)$(SERVICE_TYPES_COMMA)

# Tree anchors (RS §4.5.1 discipline): the sibling sentin8-cli, the root
# .env, ONE absolute tree run dir, and the binary-prefix chain covering this
# group's + the platform's built target dirs. Entries are ABSOLUTE --
# `vertical enroll` runs the CLI from ../sentin8/sentin8-cli, where a
# relative `chain8-*/target/debug` entry would resolve against the CLI's
# own cwd and miss.
TREE_ROOT := $(abspath ..)
PLATFORM := $(TREE_ROOT)/sentin8
CLI_DIR := $(PLATFORM)/sentin8-cli
ROOT_ENV := $(TREE_ROOT)/.env
BINARY_DIR = $(if $(RELEASE),release,debug)
CLI_BIN := $(firstword $(wildcard $(CLI_DIR)/target/$(BINARY_DIR)/sentin8-cli))
CLI_RUN = $(if $(CLI_BIN),$(CLI_BIN),cargo run --quiet --manifest-path $(CLI_DIR)/Cargo.toml --bin sentin8-cli --)

# One runtime dir for the whole tree (RS §4.5.1-2): a captain started in one
# repo and a CLI run in another must resolve the SAME control socket. The
# socket must be derived in the SHELL from the just-exported run dir --
# `$(SENTIN8_RUN_DIR)` would be a make variable (undefined here) and expand
# to /captain.sock, hiding a live captain.
define group_rundir
export SENTIN8_RUN_DIR="$(if $(XDG_RUNTIME_DIR),$(XDG_RUNTIME_DIR)/sentin8,$(TREE_ROOT)/tmp/sentin8)"; \
export SENTIN8_LOG_DIR="$(TREE_ROOT)/logs"; \
export SENTIN8_CAPTAIN_SOCK="$${SENTIN8_RUN_DIR}/captain.sock"
endef

start: ## Start THIS group: platform base + chain8, or chain8-only under the core appliance
	@test -f $(ROOT_ENV) || { echo "ERROR: no $(ROOT_ENV) -- copy .env.example" >&2; exit 1; }
	export SENTIN8_PG_POOL_MAX=$${SENTIN8_PG_POOL_MAX:-8}; \
	set -a; . $(ROOT_ENV); set +a; \
	$(group_rundir); \
	INFRA_OK=""; \
for p in 5432 6379; do (echo > /dev/tcp/127.0.0.1/$$p) 2>/dev/null && INFRA_OK="$$INFRA_OK$$p"; done; \
INFRA_UP=$$(case "$$INFRA_OK" in *5432*6379*) echo yes;; *) echo no;; esac); \
if [ "$$INFRA_UP" != "yes" ]; then \
		echo "-> dev infra down -- starting PG 18 + Valkey (RS §2.2.1)"; \
		docker compose -f $(PLATFORM)/docker-compose.yml up -d >/dev/null || exit 1; \
		for i in $$(seq 1 30); do \
			pg=vk=0; (echo > /dev/tcp/127.0.0.1/5432) 2>/dev/null && pg=1; (echo > /dev/tcp/127.0.0.1/6379) 2>/dev/null && vk=1; n=$$((pg+vk)); \
			[ "$$n" -ge 2 ] && break; sleep 1; \
		done; \
	fi; \
	APPLIANCE_RUNNING=$$(docker inspect -f '{{.State.Running}}' sentin8core-machine 2>/dev/null); \
	if [ "$$APPLIANCE_RUNNING" = "true" ]; then \
		BOOT_SCOPE="$(SERVICE_TYPES_COMMA)"; \
	else \
		BOOT_SCOPE="$(GROUP_SCOPE)"; \
	fi; \
	if $(CLI_RUN) captain services --no-infra >/dev/null 2>&1; then \
		echo "-> captain up -- starting via API (idempotent): $$BOOT_SCOPE"; \
		$(CLI_RUN) captain start "$$BOOT_SCOPE"; \
	else \
		echo "-> captain down -- scoped boot $$BOOT_SCOPE"; \
		export SENTIN8_SERVICES="$$BOOT_SCOPE"; \
		$(CLI_RUN) captain start; \
	fi

stop: ## Stop ONLY this group's instances; captain + platform stay up
	@set -a; . $(ROOT_ENV); set +a; \
	$(group_rundir); \
	if ! $(CLI_RUN) captain services --no-infra >/dev/null 2>&1; then \
		echo "(captain not running -- nothing to stop)"; exit 0; \
	fi; \
	keys="$$($(CLI_RUN) captain services --no-infra 2>/dev/null | awk -v types="$(SERVICE_TYPES)" 'BEGIN{split(types,t," "); for(i in t) want[t[i]]=1} want[$$1]{print $$(NF-1)}')"; \
	if [ -z "$$keys" ]; then echo "(no chain8 instances running)"; exit 0; fi; \
	for k in $$keys; do \
		echo "-> stopping $$k"; \
		$(CLI_RUN) captain stop-instance "$$k" || exit 1; \
	done

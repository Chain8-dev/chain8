<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Chain8 - the multi-asset settlement chain vertical

> Autonomous, Quantum-Safe, Multi-Asset Settlement Chain

**Website: [chain8.dev](https://chain8.dev/)** - the chain, the stablecoin
asset registry, and the regulatory surfaces.

## 1. Summary

Chain8 is a permissioned, account-based, deterministic settlement chain for
registered stablecoins. Every stablecoin is an asset row: its reference
currency, par value, fee cap, issuer authority, reserve eligibility and
jurisdiction are configuration, not code. Activation requires evidence of
issuer registration and approval of the applicable rules; a registry row is
not regulatory approval.

The vertical separates settlement finality from fiat movement. Chain8 records
settled balances, outstanding redemption claims and day-close exposure. It
consumes Bank8 one-way for fiat postings, payouts and the business date;
Bank8 never depends on Chain8.

## 2. Motivation

Identified participants need a shared settlement record whose order cannot be
rewritten after finality and whose monetary rules do not depend on a contract
platform. They also need controls a generic ledger does not provide: admission
bound to a legal entity and residency, authority-only issuance, par redemption
with a fee ceiling, per-asset reserve coverage and regulatory records that
survive the original operator.

Chain8 centralizes those controls in a protocol state machine and in explicit
service decisions. Full replication protects callers from each other; it does
not hide a corporate balance from the validator set.

The decision criterion is independent control. Independent operators must need
to agree on transaction order without trusting a single writer. If one
operator controls the quorum, a conventional audited ledger is simpler.

## 3. Documentation map

- `README.md` - this overview and the operational model.
- `DESIGN.md` - vertical architecture, cross-service flows, data ownership,
  auth, health, scaling, observability, failure recovery and registration.
- `BUSINESS.md` - capabilities, business rules, roles, KPIs and acceptance.
- `SECURITY.md` - the canonical platform security model inherited by Chain8.
- `design/settlement-integrity.md` - protocol decisions, evidence and failure
  scenarios.
- `design/chain8-technical-design.md` - consensus, key boundary, membership and
  confidentiality.
- `design/stablecoin-regulatory-design.md` - the issuer, reserve and
  regulatory mechanism, jurisdiction-agnostic.
- `design/jurisdiction-ca.md` - one seeded jurisdiction profile (rule
  windows, reserve classes, language rule), as configuration.
- `design/asset-types.md` - the asset-type classification: backing,
  redemption, mint evidence and income per type; the stablecoin keeps its
  current behaviour.
- `backlog.md` - open acceptance work owned by this vertical.
- `chain8-admin/` - the operator console app: an SDUI rendering host over the
  admin pages each service publishes through its registration.
- `chain8-site/` - the public website at [chain8.dev](https://chain8.dev/):
  product, app and SDK pages plus the harvested reference and API reference.
- `chain8-e2e/` - Playwright operator journeys over the BFF proxy.
- Each child repository carries `README.md`, `DESIGN.md`, `BUSINESS.md`,
  `PRODUCT.md` and `SECURITY.md` beside the implementation.

## 4. Architecture & High-Level Design

```mermaid
graph TD
    subgraph platform["Sentin8 platform"]
        AUTH["Sentin8:Auth<br/>identity and workload certificates"]
        SHIELD["Shield<br/>live policy decision"]
        BFF["Sentin8:BFF<br/>/proxy/chain8/*"]
        BUS["Sentin8:Bus"]
        CRON["Sentin8:Cron"]
        SYS["Sentin8:Sys"]
        STAT["Sentin8:Stat"]
        CAPT["Sentin8:Captain<br/>probe, scale, drain"]
    end
    subgraph bank8["Bank8 upstream (one-way)"]
        LEDGER["Bank8:Ledger<br/>fiat posting, business date"]
        PAY["Bank8:Payments<br/>transfer and clearing"]
    end
    subgraph chain8["Chain8 vertical"]
        NODE["Chain8:Node<br/>chain of record"]
        ISS["Chain8:Issuer<br/>funding, mint, redemption"]
        RES["Chain8:Reserve<br/>pinned par test"]
        REG["Chain8:Regulatory<br/>filing, notices, records"]
        SDK["Chain8:SDK<br/>wire and journal contract"]
        PG[("chain8 database<br/>one schema per service")]
    end
    subgraph external["Trust boundary"]
        HOLDER["KYC'd holder"]
        VAL["Validator set"]
        CUST["Qualified custodian"]
        REGULATOR["Competent authority"]
    end
    HOLDER -->|"HTTPS session"| BFF
    BFF -->|"user token / /proxy/chain8/*"| NODE
    BFF -->|"user token / /proxy/chain8/*"| ISS
    BFF -->|"user token / /proxy/chain8/*"| RES
    BFF -->|"user token / /proxy/chain8/*"| REG
    NODE & ISS & RES & REG -->|"verify token or workload cert"| AUTH
    NODE & ISS & RES & REG -->|"step-5 live policy"| SHIELD
    NODE & ISS & RES & REG <-->|"FORCE RLS / own schema"| PG
    NODE & ISS & RES & REG -->|"outbox relay / POST /v1/produce"| BUS
    NODE & ISS & RES & REG -->|"M2M / POST /v1/audit"| SYS
    NODE & ISS & RES & REG -->|"telemetry / Stat"| STAT
    CAPT -->|"/v1/health probe, scale, drain"| NODE
    CAPT -->|"/v1/health probe, scale, drain"| ISS
    CAPT -->|"/v1/health probe, scale, drain"| RES
    CAPT -->|"/v1/health probe, scale, drain"| REG
    CRON -->|"M2M / internal schedule run"| RES
    CRON -->|"M2M / internal schedule run"| REG
    CRON -->|"M2M / claim dispatch or reconcile"| ISS
    ISS -->|"public owner API / funding and payouts"| LEDGER
    ISS -->|"public owner API / /v1/transfers"| PAY
    RES -->|"attestation evidence"| CUST
    RES -->|"pinned supply / finalized close"| NODE
    NODE <-->|"signed votes / ML-DSA-65"| VAL
    REG -->|"approved filing and notices"| REGULATOR
    SDK -.->|"shared wire and journal contract"| NODE
    SDK -.->|"shared wire and journal contract"| ISS
    SDK -.->|"shared wire and journal contract"| RES
    SDK -.->|"shared wire and journal contract"| REG
```

The vertical database is `chain8`. Each service owns one schema and one
PostgreSQL role. A service never reads another service's tables. Cross-service
facts travel through an owner public API, a Bus event or an approved schedule
call, in that order of preference.

Each service runs as its own binary on the Sentin8 shell, with the standard
service layout: registration printer, OpenAPI document, tenant-isolated schema,
HTTP handlers, auth and policy modules. The deterministic protocol and evidence
decision cores sit behind those handlers. Remaining gaps are recorded in the
child `DESIGN.md` open questions, not claimed as live.

## 5. Key Traits and Data Structures

- `Chain` in `chain8-node` owns finalized state, the active committee, epoch
  and parent block identity. `State` is the candidate execution state.
- `Rules` is the asset-specific protocol configuration: authorities, par and
  redemption fee cap. There is no yield field.
- `Action` is asset-generic and always names the asset. It covers admit, deny,
  freeze, suspend, snapshot, mint, transfer, redeem, account close, day close
  and valuation.
- `Claim` in `chain8-issuer` retains the original payout instruction, due day,
  burn height and phase across retries.
- `Close` in `chain8-reserve` retains the pinned exposure and ordered accepted
  valuation revisions for one asset and one day.
- `Filing` and `PublicCopy` in `chain8-regulatory` separate private evidence
  from approved public metrics.
- `Action`, `Command`, `Event` and `Scope` in `chain8-sdk` define the shared
  canonical wire contract. `Owner`, `Entry`, `Validator` and `Intent` define
  tenant-scoped journal and vote-intent persistence.
- `service-registration.json` and each binary's `--print-registration`
  sections are the enrollment boundary. They declare scopes, policies, roles,
  SQL, triggers, schedules, M2M grants, admin UI and OpenAPI.

## 6. Rationale, Trade-offs, and Alternatives

- **Ordered state over wall-clock execution.** Consensus execution must not
  consult a live bank API or local time. The day-close height and business date
  are explicit inputs, so replay produces the same root on every node.
- **Authority signatures over a trusted database administrator.** Mint and
  redeem validity does not rely on who can write a table. The protocol verifies
  a complete signed action and its evidence references.
- **Full replication with explicit confidentiality limits.** Every validator
  executes the same account state. That protects holders from other API callers
  but exposes committed balances to validators; a partition or subset model is
  an unresolved owner decision.
- **Explicit pending outcomes over optimistic failure.** A lost bank response
  can mean value moved. The claim remains open until the owner confirms the
  result, and the burn cannot be reversed.
- **Per-asset reserve assessment over a pooled reserve.** A surplus for one
  stablecoin cannot cover another stablecoin's shortfall. The cost is separate
  valuation and evidence per asset.
- **Platform delegation over local implementations.** Identity, policy, Bus,
  Cron, Flow, Storage, Secrets, Stat and process supervision stay in the
  platform. Chain8 does not build a second scheduler, policy engine or ingress.
- **Rejected:** an EVM or public base layer in the trust boundary, classical
  signature fallback, a private key in configuration or a table, a blanket
  cross-schema grant, and a default operator or holder identity.

## 7. Internal Implementation & Invariants

The complete invariant list is in `DESIGN.md` section 8. The operational
invariants that apply to every Chain8 service are:

1. A request is authenticated by Sentin8:Auth and authorized by Shield against
   live-resolved roles. The JWT `scope` is a pre-filter and RLS input, never
   the authorization decision.
2. Tenant context is `env_id`. Every tenant table is ENABLE and FORCE RLS,
   `set_tenant_context` is awaited on the same connection as the data query,
   and every query carries an explicit `env_id` filter.
3. Service database roles have no `BYPASSRLS` and grant only the owning schema.
   Cross-schema reads are declared per table, never blanket.
4. Every mutation that emits an event writes the domain row, outbox row and
   audit intent in one transaction. A failed audit write prevents the domain
   commit.
5. Health is the shell-provided `GET /v1/health`: `status`, `service`,
   `version` and `build`, plus `active_connections` when metrics are enabled.
   Startup is fail-closed on invalid policy, port, database or TLS identity.
6. Platform supervision owns process count and drain. Captain probes
   `/v1/health`, scales on its busy/idle gates and drains on `upgrade-instance`.
   Services keep requests idempotent and bounded; they do not start peer
   processes or assume a single instance.
7. Telemetry is exported through the shell's tracing, error-metrics and traffic
   counter, plus the service's Stat property declared at enrollment. A service
   never exposes a second unauthenticated operational endpoint.
8. Private keys are secret references only. Protocol signing goes through the
   platform signing boundary, `sentin8:keys` (`sentin8-keys`); a missing signer
   or unreachable boundary stops the validator.

## 8. Operations & Service Contracts

### Authentication and authorization

Every Chain8 route follows the platform pipeline: extract bearer or workload
certificate, verify issuer, signature, expiry, audience and token type,
resolve tenant, apply the feature gate, decide with Shield from live roles, set
RLS context, execute and emit audit. Bearer authentication wins; the workload
certificate is the fallback when no Authorization header is present. A
delegated token preserves the acting user in `act.sub`. An unresolved tenant
is rejected, never defaulted.

Service authority scopes are declared in the enrollment sections: node reads
and mutations, issuer requests, reserve checks, and regulatory filing, notice,
complaint and policy actions. M2M workloads such as Cron, Reserve-to-Node
reconciliation and Bank8 verification are certificate-bound and receive only
the grants declared in `m2m_grants`.

### Tenant isolation and data ownership

The vertical database is `chain8`, with one schema per owning service. RLS is
part of the database schema, not an application convention. The owner service
sets tenant context and checks the current tenant before a write. Another
service reads an owner fact through the owner's HTTP API or an event, never by
joining or writing the owner's schema.

### Health and readiness

The shell owns `/v1/health`; it is a liveness endpoint and requires no bearer.
It reports `status`, `service`, `version`, `build` and, when metrics are
enabled, `active_connections`. Captain uses the probe to place and replace
instances. Domain readiness is expressed by the operations themselves: reserve
issuance is blocked while a close is incomplete or breached, a redeemer is held
while a claim is unresolved, and a validator refuses to sign when its vote
journal or signer is unavailable. Health never claims that a business
precondition is satisfied; it confirms the process is alive and reports its
drain gauge.

### Scaling and capacity

Captain owns the number of service processes and their busy/idle gates. The
service contract makes that safe:

- API handlers are stateless between requests; a retry is idempotent.
- The database pool uses the shared capped helper, defaulting to three
  connections per process and never opening a connection per request.
- Node consensus serializes by block height and validator identity. Two
  processes must never sign for the same validator identity; a restarted node
  recovers its vote intent and lock from the journal before signing.
- Issuer workers serialize per claim; a claim is dispatched from a persisted
  state and a second worker cannot send a second payout.
- Reserve evaluations serialize per asset, day and close version; a late
  evidence record appends a new revision rather than rewriting the pin.
- Regulatory generation serializes per period and scope; a duplicate period is
  idempotent and a conflicting event ID rejects the schedule.
- Backpressure is explicit: intake that cannot be durably accepted returns a
  bounded failure or pending request ID, and never grows an unbounded queue. A
  full consensus round defers to the next height.

### Observability

The shell initializes tracing and error metrics, exports OpenTelemetry when
configured, flushes the request counter to the shared publisher and publishes
the service's Stat property. Services add domain signals that distinguish
business state from process state:

- node: committed height, state root, consensus round outcome, pending
  operations, journal append failures, signer failures;
- issuer: open claims, oldest unpaid claim, due-day breaches, uncertain
  payouts, reconciliation outcomes, funding evidence rejections;
- reserve: expected closes, incomplete closes, breaches, late corrections,
  evidence age;
- regulatory: filing periods generated or blocked, notice deadlines, open
  complaints, retention holds.

Logs identify the service, tenant, operation identity and outcome. They never
contain private keys, credentials, bearer tokens or unnecessary holder details.

### Drain and upgrade

`upgrade-instance` starts the replacement, waits for it to become active and
drains the old process through the traffic gauge before stop. A Chain8 service
drains by finishing or safely refusing in-flight work: an intake transaction
commits or rolls back as one unit, a signed vote is already durably recorded
before the signature is returned, a payout dispatch is persisted before it is
sent, and an outbox row remains for the next relay when it was not marked
relayed. No service relies on in-memory state alone for a monetary decision.

### Rate limiting and abuse

The platform edge provides request-rate and bot protection. Chain8 adds domain
limits that are not throttles: the daily redemption limit during a
reserve-market liquidity shortfall is a policy state with a reason and
disclosure reference, and per-account and per-operation bounds protect the
settlement path without changing the amount a holder is entitled to redeem.

### Registration and enrollment

The group `catalog.json` names each service, binary and database variable. Each
service carries `service-registration.json` and emits its registration sections
from `--print-registration`. `sentin8-cli vertical init` creates the database
and applies declared SQL; `vertical enroll` provisions roles, scopes, policy
sets, relations, triggers, schedules, M2M grants, telemetry properties, admin
UI and OpenAPI. No platform repository contains Chain8-specific rows.

## 9. Development

Build through the group Makefile wrappers:

- `make build` builds the shared SDK first, then the service libraries, with
  the build profile and git identity stamped.
- `make build-apps` builds the Chain8:Admin operator console to `build/web`,
  which the app's enrollment points at.
- `make test` runs the SDK and every service ordinary test target.
- `make test-journal` runs the isolated PostgreSQL journal and vote recovery
  test in a disposable, network-disabled container.
- `make status` lists child repository heads and `make enroll` invokes the
  platform enrollment command.

The development fleet uses a single-validator database for execution checks.
That verifies state transition and certificate logic; it does not establish
independent validator operation, network liveness or production custody.

## 10. Unresolved Questions / Future Designs

- **Confidentiality model** - how much corporate balance and counterparty data
  the validator set sees is an owner decision.
- **Validator set and governance** - the initial participant set, weight and
  upgrade authority are runtime data and operator decisions.
- **Service runtime completion** - the services carry the standard runtime
  shell, schema, handlers and registration printers; durable block storage,
  peer transport, asynchronous owner workers and the published `chain8-sdk` tag
  remain integration work.
- **Bank integration** - the exact authenticated Bank8 lookup for a lost
  transfer response and the evidence that establishes beneficiary receipt
  remain open.
- **UI and E2E** - operator journeys run through BFF-proxied applications;
  `chain8-admin/` carries the console surface and `chain8-e2e/` the Playwright
  journeys over the BFF proxy.
- **Interoperability** - a bridge to another chain is a separate legal scope.

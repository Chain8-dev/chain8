<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Chain8 - Detailed Design Document (Vertical)

> Autonomous, Quantum-Safe, Multi-Asset Settlement Chain

[![License: Apache 2.0](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Website](https://img.shields.io/badge/website-chain8.dev-1a73e8.svg)](https://chain8.dev)

> Target architecture. [Settlement integrity](design/settlement-integrity.md)
> defines the decision, execution rules, evidence and acceptance scenarios.

Per-unit DDDs live beside each child repository:
`chain8-node/DESIGN.md`, `chain8-issuer/DESIGN.md`,
`chain8-reserve/DESIGN.md`, `chain8-regulatory/DESIGN.md` and
`chain8-sdk/DESIGN.md`. The per-mechanism design corpus is `design/`
(`chain8-technical-design.md` for the chain,
`stablecoin-regulatory-design.md` for the issuer, the reserve and the
regulatory obligations, and `jurisdiction-ca.md` for one seeded
jurisdiction profile). This document covers what is only visible at the
vertical level: cross-service flows, the chain of record, the database, the
key boundary, the operational contract and the registration contract.

## 1. Scope & Context

The vertical owns: the `chain8` PostgreSQL **database** (created by
`sentin8-cli vertical init`), the chain of record, the **stablecoin
asset registry** (one row per registered stablecoin; the mechanism is
asset-generic), the issuer surface, the reserve ledger, the regulatory
surfaces per asset, the `chain8::` SDK facade, and the runtime
registrations installed by `vertical enroll`. It owns no platform
infrastructure and no bank8 code.

**What it explicitly does NOT own:**

- Fiat movement and the business date - **Bank8:Ledger** (public
  posting API); the issuer's fiat account and the customer payout
  account are bank8 accounts.
- Identity, OIDC, JWKS, MFA, consent - **Sentin8:Auth**.
- Long-running redemption / complaint workflows - **Sentin8:Flow**.
- Timers (day close, monthly report, notice clocks, retention sweep) -
  **Sentin8:Cron**.
- Policy modules authored as functions - **Sentin8:Func** (the chain's
  protocol operations are validated in the node state machine; tenant
  policy beyond that runs as a platform function).
- Object storage (statement and report artifacts) - **Sentin8:Storage**.
- The qualified custodian's accounts and market data - the external
  custodian; the reserve ledger records positions and attestations, it
  never moves custodial assets.
- Public identity and app shells - **Sentin8:BFF**, **Sentin8:Dash**.

**Every asset is an asset record, not a code path.** An asset
row carries its type, code, reference currency (and decimals), par value,
redemption fee cap, issuer authority key reference, reserve-asset
eligibility set, and status. A second stablecoin - another reference
currency, another issuer, another reserve basket, another jurisdiction -
is a new `node.assets` row plus its reserve and regulatory configuration,
with no release. The node, the reserve ledger,
and the regulatory surfaces are **per asset** (`asset_id` on every
table that can differ between assets). No mechanism branches on a
hardcoded asset code.

The asset **type** is the asset-side half of the rule profile: it names
the backing basis, the redemption basis, the mint evidence and the income
class the mechanism reads from data - see
[design/asset-types.md](design/asset-types.md). The **stablecoin** type
(par backing, at-par redemption, fiat-posting mint evidence, no income)
is the current implementation and keeps its behaviour unchanged; the
other types in that classification are the target state, not yet built.

The **asset issuer is a separate legal entity** per registered asset;
the group is the technical boundary between the issuer, the chain, the
reserve records, and the regulator-facing surfaces. The regulator and
jurisdiction rows are runtime registry data provisioned through the operator
surface (`regulatory.regulators`, `regulatory.jurisdictions`,
`regulatory.rule_profiles`, `regulatory.return_templates`), never code
constants.

```mermaid
graph TD
    subgraph platform["Sentin8 platform (ops env, sys org)"]
        AUTH["Sentin8:Auth"]
        BUS["Sentin8:Bus"]
        CRON["Sentin8:Cron"]
        FUNC["Sentin8:Func"]
        FLOW["Sentin8:Flow"]
        SYS["Sentin8:Sys"]
        STOR["Sentin8:Storage"]
        SEC["Sentin8:Secrets"]
        BFF["Sentin8:BFF<br/>/proxy/chain8/*"]
    end
    subgraph bank8["bank8 vertical (upstream, one-way)"]
        LEDGER["Bank8:Ledger<br/>fiat postings + business date"]
        PAY["Bank8:Payments<br/>fiat payout rail"]
        RPT["Bank8:Reporting<br/>jurisdiction registry precedent"]
    end
    subgraph chain8["chain8 vertical (this group)"]
        NODE["Chain8:Node<br/>chain of record"]
        ISS["Chain8:Issuer<br/>asset registry + mint + redemption"]
        RES["Chain8:Reserve<br/>custodian positions + par test"]
        REG["Chain8:Regulatory<br/>per-asset regulator surfaces"]
    end
    subgraph external["Trust boundary: external counterparties"]
        CUST["Qualified custodian<br/>(per the asset's rule, bankruptcy remote)"]
        VAL["Independent validators<br/>(validator set, runtime data)"]
        HOLDER["Holder / merchant / corporate<br/>(KYC'd legal entity)"]
    end
    PG[("chain8 database<br/>schemas: node · issuer · reserve · regulatory ·<br/>outbox + audit_journal per service")]

    BFF -->|"user token"| NODE
    BFF -->|"user token"| ISS
    BFF -->|"user token"| REG
    NODE & ISS & RES & REG <--> PG
    NODE -->|"outbox relay / POST /v1/produce"| BUS
    ISS -->|"outbox relay / POST /v1/produce"| BUS
    RES -->|"outbox relay / POST /v1/produce"| BUS
    REG -->|"outbox relay / POST /v1/produce"| BUS
    NODE & ISS & RES & REG -->|"M2M / POST /v1/audit"| SYS
    NODE & ISS & RES & REG -->|"verify tokens / M2M identity"| AUTH
    CRON -->|"M2M / internal schedules/run"| RES
    CRON -->|"M2M / internal schedules/run"| REG
    CRON -->|"M2M / internal schedules/run"| ISS
    ISS -->|"worker verifies settled credit"| LEDGER
    RES -->|"M2M custodian attestation (secret ref)"| CUST
    ISS -->|"M2M / POST /v1/transfers (domestic scheme)"| PAY
    NODE <-->|"consensus messages / ML-DSA-65"| VAL
    HOLDER -->|"account API"| BFF
```

## 2. Runtime Architecture

**The chain of record.** `chain8-node` is the settlement chain: a
permissioned, account-based, deterministic state machine. The validator
set is runtime data; each validator runs a node with its own validator
key resolved by reference from the key boundary. A block is final when
its quorum certificate exists (more than two thirds of the validator
weight); there is no reorg past finality. The state root is a hash over
all consensus state, so two nodes that apply the same ordered
transactions cannot disagree.

**The protocol families** on the node API:

| Family | Operation | Gate |
|---|---|---|
| Transfer | move an asset between two admitted accounts | holder signature; both accounts admitted, neither frozen |
| Mint | create an asset against a reserve attestation and a fiat posting | the asset's issuer authority signature; attestation reference; fiat posting reference |
| Redeem | burn an asset and open a redemption claim | holder signature; the asset's fee cap; no minimum amount |
| Control | admit, deny, freeze, unfreeze, and the asset registry | issuer authority signature; issuer scope |

Each operation names its `asset_id`. Validation reads the asset row
(reference currency, par value, fee cap, authority, reserve eligibility)
and applies it - the same code path serves every registered asset.

**The issuer surface** (`chain8-issuer`) turns a holder redemption into
a fiat payout: it validates the claim against the asset row, submits
the burn operation to the node, then issues the fiat transfer through
bank8's transfer API (the asset's reference-currency rail: the domestic
scheme for CAD, `sepa_ct` / `sepa_instant` for EUR, `cross_border` for
another currency), and marks the claim settled only when the bank8
posting confirms. The protocol caps the fee; the service enforces the
clock and the daily limit. A payout in a currency the deployment's
rails do not carry is refused at configuration, not at request time.

**The reserve test** (`chain8-reserve`): every day at the day-close
block height, per asset, the reserve market value read from that asset's
custodian attestation must equal or exceed the par value of outstanding
supply for that asset. The supply is read at the same pinned height -
never at "now". A multi-asset deployment holds one reserve account per
asset; the check is per asset and never nets one asset's surplus
against another's shortfall.

**The regulatory surface** (`chain8-regulatory`): per asset and per
regulator, the periodic report, the incident notices, the
significant-change notices, the policy records with their summaries in
the required languages, complaint handling within the jurisdiction's
acknowledgement and resolution clocks, and the retention record. Every
clock and horizon is read from the asset's jurisdiction profile
(`regulatory.rule_profiles`), never a constant in code. A return
obligation names its asset and its template; the report's facts are the
asset's daily par checks and supply. Timers come from Sentin8:Cron;
long-lived cases run in Sentin8:Flow where a multi-step approval is
needed.

**Request lifecycle - an asset transfer** (the canonical family: auth
verify, tenant resolve, policy gate, node submission, finality wait,
audit, emit):

```mermaid
sequenceDiagram
    participant H as Holder (BFF /proxy/chain8/v1/transfers)
    participant N as Chain8:Node
    participant C as Consensus (validator set)
    participant DB as PostgreSQL (chain8)
    participant B as Sentin8:Bus

    H->>N: POST /v1/transfers (signed operation, bearer user token)
    N->>N: verify token + signature, resolve env, Shield gate
    N->>DB: BEGIN + set_tenant_context(env)
    N->>DB: idempotency key check + account admission + freeze check
    alt account frozen or not admitted
        N-->>H: 422 (no proposal)
    end
    N->>DB: persist pending operation and end intake transaction
    N->>N: execute candidate against finalized parent
    N->>C: consensus round (prevote / precommit, ML-DSA-65)
    C-->>N: quorum certificate (or round timeout)
    alt quorum certificate
        N->>DB: new tenant transaction, check parent and commit block, state, outbox and audit
        N-->>H: 200 transfer + block height + state root
        DB-->>B: outbox relay / POST /v1/produce (chain8:node:transfer:committed)
    else round timeout
        N-->>H: 202 pending, query by operation ID
    end
```

**Issuer intake.** Commit request, payload digest, audit and outbox before
returning 202. Identical retries return the same ID; conflicting payloads
return 409. Subsequent owner calls run in workers outside the request.

**Mint:**

```mermaid
sequenceDiagram
    participant O as Issuer operator (BFF /proxy/chain8/v1/mints)
    participant I as Chain8:Issuer
    participant R as Chain8:Reserve
    participant L as Bank8:Ledger
    participant N as Chain8:Node
    participant B as Sentin8:Bus

    O->>I: POST /v1/mints (asset, recipient, amount, evidence references)
    I->>I: authorize, deduplicate and persist
    I-->>O: 202 request ID
    I->>R: worker verifies reserve evidence
    I->>L: worker verifies settled credit
    alt either check fails
      I->>I: hold for reconciliation, no mint
    else both checks pass
      I->>N: signed mint with evidence and snapshot version
      N->>N: enforce posting uniqueness and available backing
      N-->>B: on finality, chain8:node:mint:committed
      B-->>I: record receipt once
      I->>B: chain8:issuer:mint:completed via outbox
    end
```

**Request lifecycle - a redemption** (at par, no minimum, three
business days, fee capped by asset, with a daily limit permitted during a
reserve-market liquidity shortfall):

```mermaid
sequenceDiagram
    participant H as Holder
    participant I as Chain8:Issuer
    participant N as Chain8:Node
    participant P as Bank8:Payments
    participant B as Sentin8:Bus

    H->>I: POST /v1/redemptions (signed asset, amount, fee, payout reference)
    I->>I: authorize, validate asset cap and persist original deadline
    I-->>H: 202 request ID
    I->>N: worker submits holder instruction and issuer receipt
    N-->>B: on final burn, chain8:node:redemption:burned
    B-->>I: project claim once
    I->>P: submit payout using claim ID
    alt outcome unknown
      I->>P: reconcile by claim ID before retry
    else matched settled posting
      I->>B: chain8:issuer:redemption:settled via outbox
    end
```

**Request lifecycle - the daily reserve test** (pinned height, not the
wall clock):

```mermaid
sequenceDiagram
    participant CRON as Sentin8:Cron
    participant R as Chain8:Reserve
    participant N as Chain8:Node
    participant CUST as Qualified custodian
    participant DB as PostgreSQL (chain8)
    participant B as Sentin8:Bus

    CRON->>R: POST /v1/internal/schedules/run (day-close)
    R-->>CRON: accepted, worker owns close
    R->>N: GET /v1/supply?asset_id=A&at_height=H
    N-->>R: outstanding supply of the asset at that height
    R->>CUST: fetch attestation (secret-ref credential)
    CUST-->>R: reserve market value + eligible-asset breakdown
    R->>DB: persist evidence, outcome and outbox atomically
    alt missing close or mismatched valuation
      R->>DB: incomplete, mint permission stays expired
    else reserve below par value of supply
        R->>B: chain8:reserve:par:breached (outbox)
        R->>DB: block the next mint until the reserve is restored
    else ok
        R->>B: chain8:reserve:par:checked (outbox)
    end
```

## 3. Data Model

One database (`chain8`), one schema per service (`node`, `issuer`,
`reserve`, `regulatory`), each table env-scoped with FORCE RLS, plus
each service's `outbox` and `audit_journal`.

```mermaid
erDiagram
    ENVIRONMENTS ||--o{ ACCOUNTS : "admits"
    ACCOUNTS ||--o{ BALANCES : "holds"
    ACCOUNTS ||--o{ ACCOUNT_HOLDERS : "maps to legal entity"
    ASSETS ||--o{ BALANCES : "denomination"
    ASSETS ||--o{ OPERATIONS : "asset of"
    BLOCKS ||--o{ OPERATIONS : "contains"
    BLOCKS ||--|| STATE_ROOTS : "hash over"
    OPERATIONS ||--o| TRANSFERS : "transfer body"
    OPERATIONS ||--o| MINTS : "mint body"
    OPERATIONS ||--o| REDEMPTIONS : "redeem body"
    REDEMPTIONS ||--o| PAYOUTS : "fiat payout"
    RESERVE_POSITIONS ||--o{ PAR_CHECKS : "aggregates into"
    BLOCKS ||--o{ PAR_CHECKS : "pinned at height"
    REGULATORS ||--o{ RETURNS : "requires"
    RETURNS ||--o{ FILING_RUNS : "generates"
    PAR_CHECKS ||--o{ FILING_RUNS : "supplies"
    ACCOUNTS ||--o{ COMPLAINTS : "may raise"
    VALIDATOR_SET ||--o{ BLOCKS : "signs"
```

Complete table inventory with purpose and visibility:

| Table | Purpose | RLS tier |
|---|---|---|
| `node.assets` | The asset registry - one row per registered asset: type, code, reference currency (and decimals), par value, redemption fee cap, issuer authority key reference, reserve-asset eligibility set, status. Each asset is one row; a new stablecoin is another, with no release; a new asset type is a rule-profile row ([design/asset-types.md](design/asset-types.md)) | env |
| `node.accounts` | Chain accounts: the account id, legal-entity holder reference, residency, admission state, status (`active`/`frozen`/`closed`) | env, holder-scoped for customer accounts |
| `node.balances` | Latest committed amount per `(account, asset)` - the single source of balances for every registered asset | env |
| `node.blocks` | Finalized blocks: height, parent hash, proposer, quorum certificate, timestamp, state root | env, append-only |
| `node.state_roots` | One canonical consensus state root per height | env, append-only |
| `node.reserve_snapshots` / `node.claims` | Versioned backing limits and burn obligations with reconciliation evidence | env |
| `issuer.requests` / `node.requests` | Local intake journal with actor, idempotency key, digest, operation ID and outcome | env, actor-scoped |
| `node.operations` | Every committed protocol operation: type (`transfer`/`mint`/`redeem`/`admit`/`deny`/`freeze`/`unfreeze`), actor, asset id, account ids, amount, fee, block height, sequence | env, append-only |
| `node.transfers` | Transfer body: from, to, asset, amount, memo, signature reference | env, holder-scoped |
| `node.mints` | Mint body: asset, amount, reserve attestation reference, fiat posting reference, authority signature reference | env |
| `node.admissions` | Admission decisions: legal entity, residency, KYC evidence reference, decision, actor, block height | env |
| `node.validator_set` | Runtime validator set: validator identity, public key, weight, status; no private keys | env (platform-ops tier) |
| `node.consensus_rounds` | Round records: height, proposer, prevotes, precommits, outcome (`certified`/`timeout`) | env |
| `issuer.redemptions` | Redemption claims: asset, holder, amount, fee, fee basis, daily limit bucket, requested_at, clock state, burn height | env, holder-scoped |
| `issuer.payouts` | Fiat payout leg: asset, bank8 posting reference, scheme, state (`pending`/`settled`/`failed`), retry count | env |
| `issuer.mint_receipts` | Mint receipts: asset, attestation reference, fiat posting reference, block height, actor | env |
| `issuer.daily_limits` | Daily redemption limit state per asset and day: why it is active (reserve-market shortfall), disclosure reference | env |
| `reserve.classes` | The asset's reserve classes as named rows: asset, class id, code, label and whether the class counts toward par coverage; env |
| `reserve.positions` | Custodian positions: asset (the stablecoin the reserve backs), custodian reference, asset class (one of the asset's eligible reserve classes), market value, as-of instant, attestation reference | env |
| `reserve.par_checks` | The daily test per asset: asset, height, supply at height, reserve market value, par value, ok/breached, actor | env, append-only |
| `reserve.attestations` | Custodian attestation records: asset, reference, fetched_at, digest, credential secret reference | env |
| `regulatory.jurisdictions` / `regulators` / `rule_profiles` / `return_templates` | The runtime jurisdiction registry: jurisdiction, regulator, per-rule-version deadline profile (complaint clocks, notice windows, review cadence, retention horizon) and return templates with captions in each required language; seeded through the operator surface (`regulatory` DESIGN) | env |
| `regulatory.filing_obligations` / `filing_runs` | Monthly return obligations and runs: period, template, generated artifact reference, certified accountant statement reference, publication state | env |
| `regulatory.incidents` | Incident notices per asset: asset, description, occurrence instant, impacts, update record, submission state | env |
| `regulatory.significant_changes` | Significant-change notices: asset where the change is asset-specific, category, notice window from the jurisdiction profile, due instant, submission state | env |
| `regulatory.policy_records` | Governance, risk management, data security, recovery-and-resolution policies: asset (or shared where the policy covers every asset), version, senior officer, review record, approved summary reference per required language, independent-review record | env |
| `regulatory.complaints` | Holder complaints: asset, received_at, acknowledged_at and resolved_at against the jurisdiction profile's clocks, outcome, corrective action | env, holder-scoped |
| `regulatory.records` | Retention ledger: asset, record class, start/stop demonstrating compliance, retain-until from the jurisdiction profile's retention horizon, protective control flags | env, append-only |
| `node.outbox` / `issuer.outbox` / `reserve.outbox` / `regulatory.outbox` | Producer tables, relayed to Sentin8:Bus | FORCE |
| `node.audit_journal` / `issuer.audit_journal` / `reserve.audit_journal` / `regulatory.audit_journal` | Local append-only audit journals, pushed to Sentin8:Sys | FORCE |

**Account lifecycle**:

```mermaid
stateDiagram-v2
    [*] --> pending_admission: legal entity submitted
    pending_admission --> admitted: KYC verified + residency recorded + admit operation
    pending_admission --> denied: deny operation
    admitted --> frozen: freeze operation (sanctions / court / issuer)
    frozen --> admitted: unfreeze operation
    admitted --> closed: close (zero balance only)
    frozen --> closed: close (zero balance only)
    denied --> [*]
    closed --> [*]
```

**Redemption claim lifecycle** (the three-business-day clock is a field
on the claim, not a promise):

```mermaid
stateDiagram-v2
    [*] --> requested: durable intake starts clock
    requested --> rejected: definitive invalid operation, no burn
    requested --> burned: final burn creates debt
    burned --> payout_pending: submit by claim ID
    payout_pending --> settled: bank8 posting confirms
    payout_pending --> reconciling: timeout or rejection
    reconciling --> settled: matched posting
    reconciling --> payout_pending: confirmed unpaid and retry authorized
    requested --> limit_deferred: daily limit active (reserve-market shortfall)
    limit_deferred --> requested: limit lifted, original deadline retained
    settled --> [*]
    reconciling --> escalated: deadline missed, debt stays open
    escalated --> reconciling: operator review
```

**Block lifecycle**:

```mermaid
stateDiagram-v2
    [*] --> proposed: proposer orders operations
    proposed --> certified: quorum certificate (> 2/3 weight)
    proposed --> timed_out: round timeout, no certificate
    timed_out --> [*]: operations re-proposed, no state change
    certified --> finalized: committed to block store
    finalized --> [*]
```

## 4. API Surface

Public endpoints (user or M2M token; Shield decides from live-resolved
roles, `scope` only pre-filters):

| Service | Endpoint | Gate | Emitted event |
|---|---|---|---|
| node | `GET /v1/accounts/{id}/balance` | `chain8:node:accounts:read` | - |
| node | `POST /v1/transfers` | `chain8:node:transfers:write` | `chain8:node:transfer:committed` |
| node | `POST /v1/mints` | `chain8:node:mints:write` (issuer authority) | `chain8:node:mint:committed` |
| node | `POST /v1/redemptions` | `chain8:node:redemptions:write` | `chain8:node:redemption:burned` |
| node | `POST /v1/accounts/{id}/freeze` / `unfreeze` | `chain8:node:accounts:admin` | `chain8:node:account:frozen` |
| node | `POST /v1/accounts/{id}/admit` / `deny` | `chain8:node:accounts:admin` | `chain8:node:account:admitted` |
| node | `GET /v1/supply?asset_id=&at_height=` | `chain8:node:supply:read` | - |
| node | `GET /v1/operations/{id}` | `chain8:node:operations:read` (actor) | - |
| issuer | `POST /v1/mints` | `chain8:issuer:mints:write` | `chain8:issuer:mint:requested` |
| issuer | `GET /v1/requests/{id}` | `chain8:issuer:requests:read` (actor) | - |
| node | `GET /v1/blocks/{height}` / `/v1/state-root/{height}` | `chain8:node:blocks:read` | - |
| issuer | `POST /v1/redemptions` | `chain8:issuer:redemptions:write` | `chain8:issuer:redemption:requested` |
| issuer | `POST /v1/daily-limits` | `chain8:issuer:limits:write` | `chain8:issuer:limit:changed` |
| reserve | `GET /v1/attestations/latest` | `chain8:reserve:attestations:read` | - |
| reserve | `POST /v1/par-checks` | `chain8:reserve:checks:write` (Cron / M2M) | `chain8:reserve:par:checked` / `chain8:reserve:par:breached` |
| regulatory | `POST /v1/filings/{period}/generate` | `chain8:regulatory:filings:write` | `chain8:regulatory:filing:generated` |
| regulatory | `POST /v1/incidents` | `chain8:regulatory:incidents:write` | `chain8:regulatory:incident:notified` |
| regulatory | `POST /v1/changes` | `chain8:regulatory:changes:write` | `chain8:regulatory:change:noticed` |
| regulatory | `POST /v1/complaints` / `POST /v1/complaints/{id}/resolve` | `chain8:regulatory:complaints:write` | `chain8:regulatory:complaint:received` / `:resolved` |
| regulatory | `GET /v1/policies` / `POST /v1/policies/{kind}` | `chain8:regulatory:policies:read` / `:write` | `chain8:regulatory:policy:published` |

Internal surfaces (Cron proxy-back, event consumer) follow the
platform's internal-API discipline: `POST /v1/internal/schedules/run`
for the timers, and direct bus consumers for event-driven reactions.

**Event flow** (outbox -> Bus -> trigger):

```mermaid
sequenceDiagram
    participant S as Chain8 service (domain write)
    participant O as {svc}.outbox (same tx)
    participant R as outbox relay
    participant B as Sentin8:Bus
    participant T as consumer (Cron / Flow / consumer group)

    S->>S: COMMIT domain row + outbox row
    R->>O: drain unrelayed row
    R->>B: POST /v1/produce (M2M, idempotency_key = row id)
    B-->>R: 2xx -> mark relayed
    B-->>T: SSE consume (stream family)
    T->>T: handle (idempotent on idempotency_key)
    T-->>B: ACK (or NACK -> retry -> DLQ)
```

## 5. Cross-Cutting Concerns

### Authentication and authorization

Every Chain8 endpoint follows the platform's eight-step pipeline: extract
bearer or workload identity, verify via Sentin8:Auth (issuer, signature,
expiry, audience and token type), resolve tenant, apply the feature gate,
decide with Shield from live-resolved roles, set RLS context on the same
connection, execute, and emit audit. The JWT `scope` claim is a coarse
pre-filter and RLS input, never the authorization decision. A user or
delegated token with an unresolved `env_id` is rejected; it is never
defaulted. A delegated token carries the acting user in `act.sub`.

Bearer authentication wins. When no Authorization header is present, the
workload certificate from the TLS-injected `X-Sentin8-Client-Cert-*`
identity is the fallback. This matters for Cron, Reserve-to-Node calls and
Bank8 workers that present a certificate and no bearer token. M2M tokens are
certificate-bound by default. No Chain8 service mints its own token, session,
API key or JWKS document.

Service authority scopes follow `chain8:{service}:{resource}:{action}`. Node
routes use read, operation, account-control and block/supply scopes; issuer
routes use request, redemption and daily-limit scopes; reserve uses
attestation and check scopes; regulatory uses filing, incident, change,
complaint and policy scopes. Every scope is registered at enrollment in
`admin_scopes` and bound to a Shield policy set. No platform SQL seeds Chain8
scopes.

```mermaid
sequenceDiagram
    participant C as BFF or workload
    participant S as Chain8 service
    participant A as Sentin8:Auth
    participant SH as Shield
    participant DB as PostgreSQL
    C->>S: HTTPS request (bearer or client cert)
    S->>A: verify token or workload identity
    alt invalid or unresolved tenant
        S-->>C: 401 or 403, no query
    else authenticated
        S->>SH: live role and relation decision
        alt denied
            S-->>C: 403 from Shield
        else allowed
            S->>DB: BEGIN + set_tenant_context
            S->>DB: domain query with explicit env_id
            DB-->>S: rows or domain error
            S-->>C: result and audit intent
        end
    end
```

### Tenant resolution and RLS

`env_id` is the tenant key. Every tenant table carries ENABLE and FORCE ROW
LEVEL SECURITY. `set_tenant_context` runs on the same connection and inside
the same transaction as the data query, because the setting is
transaction-local. Every query also carries an explicit `WHERE env_id = $N`,
which is defense-in-depth; RLS is the backstop. Each service role has no
`BYPASSRLS` and is granted only its owning schema. Cross-schema reads are
declared per table in `cross_schema_grants`, never blanket.

The Chain8 journal in `chain8-sdk` applies this contract directly: it starts
a checked tenant transaction, verifies `sentin8_current_env_id()` matches the
requested tenant before writing, and returns a protocol error on mismatch.
The integration test runs it under the restricted service role and verifies
that a cross-tenant insert is denied.

### Idempotency and exactly-once effects

Every mutation carries an idempotency key or a stable claim identity. A replay
returns the original result rather than repeating the side effect. The
outbox relay uses its row id as the Bus produce key, and consumers deduplicate
on that key. Node operations consume a funding posting exactly once across
assets; issuer claims dispatch at most once from a given persisted phase; a
reserve valuation identical to the latest is a replay, while a stale version
or reused evidence is rejected. The outbox, audit journal and domain row
commit together, so an event cannot exist without its domain change and a
domain change cannot commit without its audit intent.

### The key boundary

No private key appears in a database, configuration file, log or build
artifact. Validator, issuer-authority, reserve-authority and holder keys are
resolved by reference from the platform signing boundary, `sentin8:keys`
(`sentin8-keys`, DESIGN.md: register a key by role and label, sign exact
canonical bytes over HTTPS, never return key material). The node stores public
keys only. Each Chain8 service asks `sentin8:keys` to sign a canonical operation
or vote message under a registered key identity and verifies the returned
ML-DSA-65 signature against the public key; the platform secret store is the
reference plane and not the signing oracle. A deployment whose signing boundary
is unavailable refuses to sign instead of falling back to software keys. A
restarted validator recovers its latest vote intent and precommit lock from the
journal before it signs again.

### Audit journaling

Every state transition writes a local `{schema}.audit_journal` row in the
same transaction as the domain change. The shell pushes those rows to
Sentin8:Sys `POST /v1/audit`; a Sys outage delays delivery but never drops
the local audit intent. A failed audit insert aborts the domain transaction.
The shared `chain8-sdk` `Owner::append` implements the journal, audit and
outbox write as one statement chain under tenant control.

### TLS posture

All ingress terminates post-quantum TLS in-process through `sentin8-tls`:
X25519MLKEM768 key exchange, ML-DSA-65 certificate signatures and an
SLH-DSA-SHA2-128s root, in exclusive mode with no classical fallback.
Sentin8:Proxy is the only ingress and preserves encrypted bytes until the
owning service terminates them. The TLS layer strips client-supplied
`X-Sentin8-*` headers and injects authoritative context. An unresolvable host
is rejected rather than guessed.

### Deterministic finality and day-close

A block is final when its quorum certificate exists: strictly more than two
thirds of configured validator weight from distinct ML-DSA-65 signatures.
There is no reorg past finality. The day-close supply is read at the pinned
block height, never at the current wall clock. The reserve service asks the
node for the supply at that height and compares it with the reserve value at
the same instant, per asset.

### Confidentiality and public surface

Committed balances and counterparties are visible to the holder's own call,
the issuer and the validator set as replicated state. The chain API never
exposes one holder's counterparties to another. The public surface is
aggregate supply, the day-close state root and the operation record a
regulator is entitled to. How much corporate balance detail the validator set
sees is not fixed; full replication is the current design and the
confidentiality alternative is an open question.

### No yield

No protocol operation pays interest or yield tied to holding an asset, and
the asset definition carries no rate field. A transaction-tied reward is a
separate product decision outside the asset. The rule applies per asset
because it is evaluated against that asset's rule set.

### Rate limiting and abuse

The platform edge applies request-rate and bot protection. Chain8 adds
domain controls: mutations are bounded per account and operation family, and
the daily redemption limit during a reserve-market liquidity shortfall is a
recorded policy state with a disclosure reference, not merely a transport
throttle.

### Health and readiness

Each service exposes the shell-owned `GET /v1/health`, which requires no
bearer and reports `status`, `service`, `version`, `build` and, when metrics
are enabled, `active_connections`. Captain probes this endpoint for placement,
restart and rolling replacement. Domain readiness is expressed by operation
outcomes, not by the liveness response: an incomplete or breached reserve
close blocks mint, an unresolved payout keeps a claim open, and a validator
refuses to sign when its journal or signer is unavailable. The health payload
never claims a business precondition is met.

### Observability

The shell initializes tracing and error metrics, exports OpenTelemetry when
configured, flushes the request counter and publishes the service's Stat
property declared at enrollment. Domain telemetry distinguishes business
state from process state: committed height and round outcome, pending and
oldest unpaid claims, incomplete and breached closes, filing periods blocked,
notice deadlines and retention holds. Logs carry service, tenant, operation
identity and outcome, never private keys, credentials, bearer tokens or
unnecessary holder detail.

### Registration and enrollment

`catalog.json` at the group root names every service, binary and database
variable. Each service carries `service-registration.json` and emits its
registration sections from `--print-registration`: service identity, admin
scopes, SQL, PostgreSQL roles, Shield policy sets, relations, event triggers,
schedules, M2M grants, telemetry property, admin UI and OpenAPI. `vertical
init` creates the `chain8` database and applies the declared SQL;
`vertical enroll` provisions the runtime rows. No platform repository
contains Chain8-specific seed data.

## 6. Failure Modes & Recovery

```mermaid
flowchart TD
    A["Operation submitted"] --> B{"Consensus round"}
    B -->|"quorum certificate"| C["Block finalized"]
    B -->|"timeout"| D["Pending; reconcile by operation ID"]
    C --> E{"Outbox relay"}
    E -->|"Bus 2xx"| F["Relayed"]
    E -->|"Bus down"| G["Row stays; retry with backoff"]
    G --> H["DLQ after max attempts"]
    H --> I["Manual replay by row id (idempotent)"]
    C --> J{"Payout (redemption)"}
    J -->|"bank8 posting confirms"| K["settled"]
    J -->|"rail rejects / times out"| L["Reconcile by claim ID"]
    L -->|"window exhausted"| M["Escalated; claim remains open"]
    C --> N{"Daily par test"}
    N -->|"reserve covers par"| O["par:checked"]
    N -->|"reserve below par"| P["par:breached; mint blocked"]
    N -->|"missing evidence"| Q["Incomplete; mint blocked"]
    DRAIN["upgrade-instance"] -->|"health gauge drain"| ZERO["zero-downtime swap"]
```

| Failure | Behaviour | Recovery |
|---|---|---|
| Validator offline | Finality stalls without quorum | Restore quorum under the existing set before authorizing any change |
| Equivocation | Conflicting votes for the same height, round and step | Preserve evidence; exclude removed weight from the effective epoch |
| Round timeout | Local outcome unknown | Query by operation ID; preserve locks across rounds |
| Signer interrupted | Vote intent persisted, signature not returned | Recover the same position and retry only the identical intent |
| State-root divergence | The node refuses to commit a block whose computed root differs from its peers' quorum | Replay from the last common height; divergence is a node defect, never a silent fork |
| Reserve attestation unavailable | Mint refused; redemption continues | Refresh evidence and reconcile the missing period |
| Fiat posting missing on mint | Mint refused (fail-closed) | The issuer re-checks the bank8 posting |
| Payout rail down | Claim stays open | Reconcile before retry and escalate at deadline; the burn stands |
| Day-close not reached | Incomplete; no substitute height | Block mint and recover the same period |
| Key boundary outage | Validator and issuer operations fail closed; no software fallback | Restore the signing boundary |
| Cron outage | Timers are proxy-backed and idempotent per period | Cron replay re-runs the same period without duplicating a row |
| Bus outage | Outbox rows persist and retry | Relay drains on recovery; audit is journaled locally |
| Pool saturation | Bounded pool queues work; requests fail fast rather than cascade | Captain drain and bounded retry; no unbounded connection growth |
| Policy or port misconfigured | Shell refuses startup | Fix configuration; startup is fail-closed |
| Audit write failure | Domain transaction rolls back | Retry the whole mutation with the same idempotency key |

Recovery ownership is explicit. Sentin8:Bus owns redelivery and DLQ; the
platform shell owns relay retry budgets and audit pushing; Captain owns
process replacement and drain. Chain8 services own guarded state transitions,
idempotent intake and the persisted evidence needed to reconstruct a decision.

## 7. Concurrency & Performance Model

### Scaling model

Captain owns process count per service and applies busy/idle gates and rolling
replacements. Each Chain8 service is therefore horizontally safe only where
its state is in PostgreSQL and its external effects are idempotent:

- **Node** - one validator identity must map to one active signing process.
  Consensus serializes by height and validator identity, and a restarted node
  recovers its vote lock from `node.vote_intents` before signing. Execution
  handlers are stateless between requests.
- **Issuer** - intake commits a request, deduplicates on its key and returns a
  request identity. Workers serialize per claim and persist dispatch intent
  before sending. A second instance cannot issue a second payout for the same
  claim.
- **Reserve** - evaluations serialize per asset, day and close version. The
  original pin is immutable; a late statement appends a revision.
- **Regulatory** - generation serializes per scope and period; duplicate
  movement IDs are idempotent and conflicting duplicates reject the schedule.
- **All services** - database access uses the capped platform pool (default
  three connections per process) and never opens a per-request connection.
  Backpressure returns 503 before intake or 202 for accepted pending work; no
  unbounded in-memory queue is permitted.

```mermaid
graph LR
    subgraph node["chain8-node process"]
        API["API handlers<br/>axum router"]
        CONS["consensus task<br/>propose / prevote / precommit"]
        STORE["block store writer<br/>append-only by height"]
        RELAY["outbox relay<br/>row id = idempotency key"]
        AUDIT["audit pusher<br/>local journal to Sys"]
    end
    subgraph shared["shared platform"]
        POOL["PgPool (capped)"]
        SIGN["Sentin8:Keys signing boundary<br/>(ML-DSA-65 by key reference)"]
        BUSC["Bus client (M2M)"]
        STAT["Stat publisher"]
    end
    API --> POOL
    API --> CONS
    CONS --> SIGN
    CONS --> STORE
    STORE --> POOL
    RELAY --> POOL
    RELAY --> BUSC
    AUDIT --> POOL
    API --> STAT
```

### Hot paths and caches

Balance and supply reads are indexed by account, asset and height. Consensus
state copies, serializes and hashes the candidate state; the cost grows with
registry and account size. No latency or throughput bound is claimed until it
is measured against full replay and a realistic registry. The hot paths hold
no cross-request mutable cache.

### Drain and upgrade

`upgrade-instance` starts the replacement, waits for `Active` and drains the
old process through the health `active_connections` gauge before stop. During
drain, an intake transaction commits or rolls back atomically, a vote intent
is already durably written before the signature returns, a payout dispatch is
persisted before it is sent and an unrelayed outbox row survives for the next
relay. No monetary decision depends on process memory alone.

## 8. Invariants, Insecure-Defaults Rejected, Unsafe Rationale

1. **Supply changes only by authority** - per asset, an authority-signed
   `mint` or a holder-signed `redeem`; nothing else creates or destroys
   an asset. A mint carries the settled evidence the asset's rule profile
   requires: a fiat posting and reserve attestation for a stablecoin, a
   subscription or custody attestation for another asset type
   ([design/asset-types.md](design/asset-types.md)).
2. **No private key in any table, config, log, or artifact** - key
   references only; no software-key fallback.
3. **Backing test at a pinned height, per asset** - supply at the
   day-close height vs that asset's reserve market value at the same
   instant, evaluated against the asset's backing basis (par for a
   stablecoin, net asset value or spot value for another type); no
   netting across assets.
4. **The fee cap is protocol-enforced** - a redemption fee above the
   asset's cap is invalid at validation, and the redemption gross is the
   asset's redemption basis (par for a stablecoin, net asset value or a
   delivery for another type).
5. **No minimum redemption** - a request for any positive amount is
   valid.
6. **No holder yield** - the asset definition carries no rate; no
   operation credits interest on a balance. An issuer's declared
   distribution is permitted only for an asset type whose rule profile
   declares the income class, and only on that declared schedule
   ([design/asset-types.md](design/asset-types.md) §6).
7. **Admitted, KYC'd accounts only** - no anonymous address; a frozen
   account's transfer legs fail.
8. **Deterministic state root** - same ordered transactions, same root;
   history is append-only.
9. **No EVM, no public base layer, no classical signature fallback.**
10. **Records retained for the jurisdiction's retention horizon after
    they stop demonstrating current compliance.** The horizon is a rule
    profile row, not a code constant.
11. **Asset-agnostic mechanism** - every mechanism reads the asset row and
    its rule profile; no branch on a hardcoded asset code. A new stablecoin
    is a new row, not a code path; a new **asset type** is a rule-profile
    row plus the mechanism branches on the type's declared basis
    ([design/asset-types.md](design/asset-types.md)).

Insecure defaults rejected: a deployment without a signing boundary,
an empty validator set, a mint without an attestation reference, a
transfer between unadmitted accounts, a reorg past finality, and a
redemption fee above the cap are all refused - none has a permissive
default.

## 9. Testing Strategy

```mermaid
graph TD
    E2E["chain8-e2e: operator journeys over BFF (UI-only)"] --> INT["Integration: node + issuer + reserve + regulatory against chain8 DB"]
    INT --> UNIT["Unit: state machine, operations, fee cap, freeze, admission, state root"]
    CONS["Consensus: safety + liveness + reorg refusal"] --> INT
    RES["Reserve and reporting: pinned-height tests"] --> INT
```

- **Unit** - every operation's validity and invalidity; the state-root
  equality over replay; fee-cap boundaries (zero, at the asset's cap,
  above the asset's cap); admission and freeze; no-yield absence.
- **Consensus** - no two conflicting certificates at one height;
  equivocation removal; timeout changes no state.
- **Reserve and reporting** - the par check at a pinned height; the
  three-business-day clock; the 7-day / 30-day complaint timers; the
  7 / 30 / 60-day notice windows; retention horizon.
- **Integration** - the node, issuer, reserve, and regulator services
  against the `chain8` database with the outbox relay.
- **E2E** - `chain8-e2e/` carries the Playwright operator journeys, UI-only
  through the browser and the BFF proxy; no direct SQL and no direct backend
  calls. It walks every published page of the four services, drives the operator
  journeys (asset registry and operation intake, mint and redemption intake,
  claim reconciliation, reserve-class seed and par verdict, jurisdiction
  registry, notices, complaints, policies, retention records and filings), and
  proves the refusal and tenant boundaries. The run provisions its own tenant
  and staff operator; it needs a running fleet and `SENTIN8_DOMAIN` to execute.
- **Operator console** - `chain8-admin/` is the staff-only console app and an
  SDUI rendering host: each service publishes its admin pages
  (`GET /v1/admin/ui/{page}`) and admin data (`GET /v1/admin/{resource}`), the
  console paints them through the shared `Sentin8SduiPage`, and `admin_ui` in
  each service's registration publishes the sidebar entries at enroll. Each
  service's `tests/admin_ui.rs` pins that every registered page resolves and
  every data endpoint a page points at is served; `make lint` and `make test`
  cover the console theme, route parsing and shell rendering.

## 10. Open Questions

- **Confidentiality model** - the partition or validator-subset model
  for corporate balances is not fixed in this design; see
  `chain8/design/chain8-technical-design.md` §7.
- **Validator set size and governance** - runtime data; the initial
  participant set and the upgrade authority are an owner decision.
- **Interoperability** - API and SDK only today; a bridged
  representation on another chain would be a new legal scope, not a
  feature of this design.
- **Assessment-fee tiers** - the regulator's fee schedule is registry
  data; the reporting service records the period, not the formula.
- **Asset admission governance** - who may add a stablecoin asset to a
  deployment (an issuer authority plus an operator approval) is an
  owner decision; the mechanism is the asset registry row, the
  activation flow is the `node.assets` status transition.
- **Cross-asset settlement** - atomic exchange of two assets is not in
  this design; a transfer moves one asset. A future asset-to-asset
  exchange is a separate operation with its own reserve and regulatory
  consequences.

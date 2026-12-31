# AGENTS.md - Chain8 Operating Rules

> Binding for all AI agent work opened in the `chain8/` repo group. Inherits
> the platform rules from the aggregation root `../AGENTS.md` (the canonical
> file); this file carries the shared digest below plus the chain8-specific
> facts and invariants. Nothing here loosens a platform rule.


## Identity and kind

- Domain unit: **vertical**. GitHub org: `Chain8-dev` (domain `chain8.dev`).
- Group version: `VERSION` = `1.0.0` (carried by group `CHANGELOG.md`).
- Platform facade: `sentin8` git tag `sdk-v1.0.10`. Upstream bank8 facade:
  `bank8-sdk`, current tag `bank8-v1.0.1` (public, Bank8-dev).
- Group facade: `chain8-sdk` (crate namespace `chain8::`), tag
  `chain8-v1.0.0`.
- Registry: `catalog.json` (group root, captain catalog via
  `SENTIN8_CAPTAIN_CATALOG_PATHS`).
- Regulated perimeter: the chain is **asset-generic** - any stablecoin is
  a row in the stablecoin asset registry, and any jurisdiction is a
  configuration row. The issuer is the regulated entity; the chain is the
  settlement rail it operates with the validator set. Asset rows,
  regulator rows, jurisdiction rows, rule profiles (deadlines, reserve
  classes, language rule) and the qualified custodian are **runtime
  registry data** provisioned through the operator surface - never hardcoded in
  code or prose identifiers.

## Repository map

| Repo | Role |
|---|---|
| `chain8/` | Group root (this repo): Makefile, catalog, docs, design corpus |
| `chain8-node/` | The settlement chain: BFT consensus, deterministic account-based state machine, stablecoin asset registry, block store, chain API |
| `chain8-issuer/` | The issuer surface: asset registry, account admission, freeze, mint, redemption |
| `chain8-reserve/` | The reserve ledger: qualified custodian positions per asset, the daily par test per asset at the day-close block |
| `chain8-regulatory/` | Per-asset regulatory surfaces: periodic reports, incident and significant-change notices, policies, complaints, records |
| `chain8-sdk/` | Facade SDK workspace (`chain8::…` namespace) |
| `chain8-admin/` | The operator console app: staff-only SDUI rendering host over the service-published admin pages |
| `chain8-site/` | The public website at chain8.dev (Docusaurus on `@sentin8/site-engine`): product/app/SDK pages plus the harvested reference and API reference |
| `chain8-e2e/` | Playwright suite: operator journeys over the BFF proxy |

## Build, run, and enroll

- Group make targets: `make build` (DAG: `build-sdk` -> `build-services`),
  `make build-apps` (Flutter web app bundle), `make test`, `make clean`,
  `make status`, `make enroll`.
- Compile only via make targets; builds are stamped
  (`SENTIN8_BUILD_PROFILE`, `SENTIN8_GIT_SHA`).
- Dependencies: `sentin8 = git = "https://github.com/Sentin8/sentin8-sdk",
  tag = "sdk-v1.0.10"`, `bank8 = git = "https://github.com/Bank8-dev/bank8-sdk",
  tag = "bank8-v1.0.1"` - tags only, no path deps, no `[patch]` overrides.
- The dependency on bank8 is **one-way** (chain8 calls bank8 public APIs for
  fiat movement and the business date; bank8 never references chain8).
- A validator runs `chain8-node` against its own database instance; the
  development fleet runs a single-validator network in the `chain8`
  database. The validator set is runtime data, never a build artifact.

## Registration contract

- `catalog.json` entry per service: `service_type` (`chain8:node`,
  `chain8:issuer`, `chain8:reserve`, `chain8:regulatory`), `binary`,
  `database_env_vars` (`CHAIN8_{SERVICE}_DATABASE_URL`).
- Each service repo carries `service-registration.json`; scopes, event
  triggers, schedules, SQL, M2M grants, PostgreSQL roles, policy sets,
  relations, admin UI and OpenAPI are emitted by the binary's
  `--print-registration --section=...` and applied by
  `sentin8-cli vertical init` then `vertical enroll`.
- PostgreSQL roles: one per service (`chain8_{service}_service`,
  `bypass_rls: false`, database `chain8`), cross-schema reads declared per
  table, never blanket.
- Event names carry the `chain8:` prefix: `chain8:node:block:committed`,
  `chain8:node:transfer:committed`, `chain8:issuer:redemption:requested`,
  `chain8:issuer:redemption:settled`, `chain8:reserve:par:checked`,
  `chain8:reserve:par:breached`, `chain8:regulatory:filing:submitted`.

## Testing

- Unit tests pin the state machine: every protocol operation's validity and
  invalidity, deterministic state-root equality over replayed histories, the
  fee-cap boundary, the freeze and admission rules.
- Consensus tests pin safety (no two conflicting quorum certificates at one
  height) and the reorg refusal past finality.
- The reserve test and the reporting timers are tested against a pinned
  day-close height, never against the wall clock.
- `chain8-e2e` is UI-only through the browser and the BFF proxy; no direct
  SQL, no direct backend calls.

## Group invariants

1. Supply changes only by an authority-signed `mint` (carrying the settled
   evidence the asset's rule profile requires: a reserve attestation
   reference and a fiat posting reference for a stablecoin, a subscription
   or custody attestation for another asset type) or a holder-signed `redeem`
   (fee within the asset's cap, creating a redemption claim). There is no
   other supply-changing operation.
2. **No private key in any table, config, log, or artifact.** Validator,
   issuer-authority, and account keys are resolved by reference from the key
   boundary (`chain8/DESIGN.md` §5); secret references only.
3. The daily backing test reads supply at the day-close block height and the
   reserve market value at the same instant, **per asset**; the reserve must
   equal or exceed the outstanding supply on the asset's backing basis (par
   for a stablecoin, net asset value or spot value for another type), and no
   asset's surplus offsets another's shortfall.
4. Redemption is on request, with no minimum, within the asset's rule
   window, and the gross is the asset's redemption basis (par for a
   stablecoin, net asset value or a delivery for another type); a fee above
   the asset's own fee cap is invalid at protocol validation.
5. No yield or interest tied to holding any asset exists in any protocol
   operation or product configuration; transaction-tied rewards are not
   holder rewards. An issuer's declared distribution is permitted only for
   an asset type whose rule profile declares the income class, and only on
   that declared schedule (`chain8/design/asset-types.md` §6).
6. Every account maps one-to-one to a KYC'd legal entity with its residency
   recorded. Only admitted accounts hold or receive any asset; a frozen
   account's transfer legs are invalid at execution.
7. Deterministic finality: a committed block's state is final; the same
   ordered transactions produce the same state root on every node. Chain
   history is never deleted or rewritten.
8. Records demonstrating compliance are retained for the jurisdiction's
   retention horizon after they stop demonstrating current compliance.
9. No Ethereum, no EVM, no Solidity, no public base layer in the trust
   boundary. Signatures are post-quantum (ML-DSA-65) with no classical
   fallback.
10. **Asset-generic mechanism**: every operation names an `asset_id` and
    validation reads the `node.assets` row and its rule profile; no
    mechanism branches on a hardcoded asset code. A new stablecoin is an
    asset registry row plus its reserve and regulatory configuration, not a
    release; a new **asset type** is a rule-profile row plus the mechanism
    branching on the type's declared basis (`chain8/design/asset-types.md`).

## Documentation map

- Group level: `README.md` (overview), `DESIGN.md` (vertical design),
  `BUSINESS.md` (business rollup), `CHANGELOG.md`, `VERSION`.
- Design corpus: `chain8/design/` (per-mechanism technical designs;
  `jurisdiction-ca.md` is one seeded jurisdiction profile; `asset-types.md`
  is the asset-type classification).
- Per repo: `README.md` + `DESIGN.md` + `BUSINESS.md` (+ `PRODUCT.md`,
  `SECURITY.md` where carried), per `documents.md`.

<!-- AGENTS-DIGEST-START -->
## Platform Rules Digest

The binding rule set, restated compactly. This block is the embeddable
source of truth: every domain-unit group (`{group}/AGENTS.md` in each
vertical and extension repo) carries it verbatim - verified by
`scripts/check-agents-md.sh`. The sections below the digest expand these
rules; when the digest and a long section disagree, the long section wins
and the digest is repaired.

- **English only** in all communication and all written artifacts.
- **No em/en-dash** (U+2014/U+2013) in any repo artifact - use a spaced
  plain hyphen. Range and compound hyphens keep plain `-`.
- **No machine-absolute paths** (`/home/...`, `/Users/...`, drive letters)
  in any artifact - repo-relative or runtime-resolved references only;
  dependency pins by git tag, never local path deps or `[patch]` shims.
- **Scratch files only under `/tmp/`** (system temp, never tracked); never
  pipe raw output into the transcript - redirect to a `/tmp/` file, then
  read a small window.
- **Terminal discipline**: no `!` inside double quotes; check every
  command's result before continuing; chain defensively.
- **Design-first**: no implementation without a design-doc update + a
  `backlog.md` story + the service `README.md`/`DESIGN.md`/`BUSINESS.md`
  refresh, in the same change as the code. Comments reference `DESIGN.md`.
- **Documentation follows `documents.md`**: greenfield, reality over plans,
  no migrations/history/dates in docs, rustdoc standard for public items.
- **No service counts and no implementation-language names** in doc/site
  prose ("eleven services", "Rust service", "Built with Rust" badges are
  banned); literal make targets, file names, and code-fence hints are fine.
- **Target state only** - no phases, waves, transitional defaults, or
  partial ships.
- **SDK version discipline**: platform SDK is `1.0.x`; only the patch
  component changes without owner approval; pins propagate by git tag.
- **Event names**: `vertical:service:resource:operation`, colon-separated,
  no dots. Scope names follow the same shape.
- **Zero vertical references in the platform group**; verticals never touch
  the platform database; every cross-service edge rides one of the four
  planes (`acme`/`auth`/`sys`/`bus`), one-way, never on the request path.
- **Restarts/deploys only via the group Makefile wrappers** (Sentin8:Captain
  under the hood); no `pkill`/`kill`/direct CLI when a make target exists.
- **Compile only via make targets** (`make build` at group root, the
  service repo's `make build`); never run `cargo build/check/clippy`
  directly; a warning-emitting build is not acceptable.
- **No migration code** - greenfield; change the `CREATE TABLE` schema and
  structs, re-run init; `sqlx::query!` caches are committed per repo.
- **E2E is UI-only** through the browser + BFF proxy; no direct SQL, no
  direct backend calls, no auth bypass in tests.
- **Tenant isolation is mandatory**: RLS + `FORCE ROW LEVEL SECURITY` on
  every tenant table, `set_tenant_context` awaited on the same connection,
  explicit `env_id` filters, Shield (`sentin8-policy`) decides authorization
  from live-resolved roles, `scope` only pre-filters.
- **Persistence via Sentin8:DB / Sentin8:Storage only**; secrets as
  references; capped connection pools; each service its own schema, its own
  PostgreSQL role - cross-schema reads declared `cross_schema_grants`,
  never blanket.
- **Service data access order**: membus refresh → Bus event → owner HTTP
  API; never another service's tables; events self-contained in payload;
  triggers declared in `vertical-registry.json`, registered at enroll.
- **Domains derive from `SENTIN8_DOMAIN`** - nothing hardcoded; Sentin8:Proxy
  is the single ingress; post-quantum TLS exclusive via `sentin8-tls`.
- **Flutter**: one shared package (`sentin8/sentin8-flutter`); apps never
  call backends directly - always `Bff8ApiClient` through Sentin8:BFF.
- **Group repos**: services/apps are sibling child repos, facade SDKs are
  separate tag-pinned git repos; registration via `catalog.json` +
  `service-registration.json` + the binary's `--print-registration`, applied
  by `sentin8-cli vertical init` / `vertical enroll`.
<!-- AGENTS-DIGEST-END -->

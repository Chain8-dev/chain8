<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Chain8 - Vertical backlog

Design references: [group design](DESIGN.md),
[technical design](design/chain8-technical-design.md),
[regulatory design](design/stablecoin-regulatory-design.md) and the
[asset-type classification](design/asset-types.md).

Chain8 owns the settlement rail. Registered stablecoins are asset rows, subject
to verified issuer registration; the issuer is accountable for redemption.

## CHAIN8-1 acceptance stories

[Integrity](design/settlement-integrity.md) defines the accounting
examples. Dependencies identify prerequisites for acceptance. All stories
remain open until the owner supplies the stated evidence.

| ID | Priority | Est | Owner and acceptance | Depends on | Source |
|---|---|---|---|---|---|
| CHAIN8-2 | P0 | M | Operator: document independent control of validator weight, upgrade approvals, balance visibility and signing provider; reject an unapproved deployment. | None | Integrity 1 |
| CHAIN8-3 | P0 | L | Compliance: record applicable effective rules, issuer status, custody segregation, payment-provider scope and publication approval. Missing evidence keeps the asset in draft. | None | Integrity 1, regulatory design 1 |
| CHAIN8-4 | P0 | M | SDK: publish canonical signed operation and event fixtures. Reject changed tenant, asset, sequence, version or body. | None | Integrity 2 |
| CHAIN8-5 | P0 | L | Platform integration: verify enrollment, forced tenant isolation, Shield denials, signing outage refusal, atomic audit and duplicate-safe outbox delivery. | 2, 4 | Group design 4-5 |
| CHAIN8-6 | P0 | L | Node: replay mixed assets from genesis; prove identical roots, conservation, admission, freeze, exact fees, overflow rejection and no yield. | 4 | Integrity 2, 6 |
| CHAIN8-7 | P0 | L | Node: independently review consensus and test partitions, restart with locks, duplicate votes and epoch change. No conflicting certificates or finality without quorum. | 2, 5, 6 | Technical design 3 |
| CHAIN8-8 | P0 | L | Reserve: test holiday closes, missing valuations, stale snapshots, independent breaches and recovery at the original pinned height. | 4, 6 | Integrity 3, 5 |
| CHAIN8-9 | P0 | M | Issuer: verify Bank8 posting identity, business calendar, rail idempotency and lookup after lost responses. Disable unsupported currency routes. | 4 | Integrity 3-4 |
| CHAIN8-10 | P0 | L | Issuer and Node: race two mints against limited backing, reuse a posting across assets and reconcile unminted funds. No duplicate or excess supply. | 5, 6, 8, 9 | Integrity 3, 6 |
| CHAIN8-11 | P0 | L | Issuer and Node: recover a burn after worker failure, reconcile an unknown payout once, preserve the original deadline and release backing only after matched evidence. | 5, 6, 8, 9 | Integrity 4, 6 |
| CHAIN8-12 | P0 | L | Regulatory: reproduce filings from pinned evidence, distinguish residency cohorts and validate the public copy in each required language against an approved field list. | 3, 8, 10, 11 | Integrity 5, regulatory design 4 |
| CHAIN8-13 | P0 | L | Regulatory: exercise complaint, incident, change and policy clocks, fee notices, retention holds and insolvency handover with outstanding claims. | 3, 5, 11 | Regulatory design 2-4 |
| CHAIN8-14 | P1 | L | Operations: benchmark finality percentiles at agreed load and validator topology, recover from quorum and Bus outages and compare every replayed root. | 7, 10, 11 | Group design 6-9 |
| CHAIN8-15 | P1 | L | E2E: use browser and BFF only to admit holders, register another asset, mint, transfer, freeze, redeem and review a breach and filing. Verify tenant denial. | 7, 12, 13 | Group design 9 |
| CHAIN8-16 | P1 | L | Asset types: add the asset type to the asset rule row (backing basis, redemption basis, mint evidence, income class, decimals, reference-code width); the `stablecoin` type keeps its current behaviour. Thread the type basis through the node mint/redeem, the reserve close and valuation, and the regulatory breach count; generalise mint evidence and the redemption payout leg per type; seed the type rows. Design: [design/asset-types.md](design/asset-types.md) (research and classification), `DESIGN.md` section 8 invariants 1, 3, 4, 6, 11. | CHAIN8-1 | Asset types research |

### Contract acceptance evidence

CHAIN8-9: [bank owner checks](chain8-issuer/DESIGN.md#bank8-owner-contract)
must distinguish a clearing credit from a completed beneficiary payout.

CHAIN8-8 through CHAIN8-13: `make test` exercises the
[issuer](chain8-issuer/DESIGN.md), [reserve](chain8-reserve/DESIGN.md)
and [regulatory](chain8-regulatory/DESIGN.md) domain rules. Independently
verify provider responses, enrollment and recovery against the deployed owners.

CHAIN8-4: `make test-sdk` verifies [signed payloads](chain8-sdk/DESIGN.md).
CHAIN8-5: verify [journal isolation](chain8-sdk/DESIGN.md#2-runtime-architecture)
and transaction rollback under a non-bypass database role.
The transfer fixture must match the node's encoder byte for byte.

### Node acceptance evidence

CHAIN8-6 and CHAIN8-8 require [lifecycle checks](chain8-node/DESIGN.md#lifecycle-controls)
for denial, open debt at closure and stale issuance after close.

CHAIN8-7: `make test-node` checks the [certified history](chain8-node/DESIGN.md#certified-history)
against partitions, duplicate identities, replay and membership rotation.
The [vote journal](chain8-sdk/DESIGN.md#request-lifecycle---validator-vote-intent) must reject
conflicting votes after a connection restart and retain the prior lock.
Test [validator voting](chain8-node/DESIGN.md#validator-voting) against stale
unlock proofs, insufficient weight, storage failure and signer interruption.

CHAIN8-5: the service binaries, schemas and registration printers are present
(`chain8-{node,issuer,reserve,regulatory}`); each exposes `/v1/health`, the
enrolled scopes and policy sets, and the OpenAPI drift test. The remaining
enrollment proof is a live `vertical init`/`enroll` run against a provisioned
platform database.

CHAIN8-14: no benchmark result is claimed; the operations surface (health,
supply at height, state root, outbox count, journal summary) is implemented.

CHAIN8-15: `chain8-e2e` carries the Playwright operator suite, UI-only through
the browser and BFF, and `chain8-admin` carries the staff console that surfaces
the asset registry, operation intake, mint, redeem, claim, reserve, regulatory
and filing actions. The console is an SDUI rendering host: every service page is
published by its owning service (`GET /v1/admin/ui/{*page}`) and each service's
`tests/admin_ui.rs` pins that every registered page resolves and every data
endpoint it points at is served. The admin UI route is a wildcard so the
two-segment form pages the sidebar and page actions link to (`assets/new`,
`mints/new`, `valuations/new`, `filings/new`) reach their handler; a
single-segment capture matched only the list page and the form answered 404.

The suite runs eight spec files covering the published surface:
`tests/sdui_pages.spec.ts` walks all forty-two pages of the four services and
fails on any renderer error state; `tests/node.spec.ts`, `tests/issuer.spec.ts`,
`tests/reserve.spec.ts` and `tests/regulatory.spec.ts` drive the operator
journeys through the console forms and row actions (asset register and status
transitions, operation intake, mint and redemption intake, daily limit, claim
dispatch/settle/unpaid, reserve-class seed, pinned close and par verdict,
incident/change/complaint/policy/retention records, filing generate and submit,
legal hold); `tests/refusals.spec.ts` proves the unauthenticated read, the
CSRF-less mutation and the unknown-page error; `tests/tenancy.spec.ts` proves
the cross-instance session refusal and the generic second-asset path;
`tests/chain8_operator.spec.ts` proves the console bootstrap and the foreign
tenant canary. Global setup provisions the tenant org/env, enables the four
chain8 services, installs the console instance and creates the staff operator;
the preflight guards (`assertNoBackdoor`, `assertSubtitles`) run before any
test.

The suite now also carries `chain8-e2e/DESIGN.md` and `BUSINESS.md` (the group
documentation set) and an SDUI contract spec (`tests/sdui_contract.spec.ts`)
that compares the console page manifest with each service's own published page
definition - title equality, unknown-route 404 and page-level action targets
resolving in the same service - so a page a service adds cannot silently escape
the page walk. Additional journeys cover the node overview counters, the issuer
verified-funding record, and the operator sign-out boundary (forty scenarios in
nine spec files).

The suite typechecks (`npm run lint`), passes the guards (`npm run guards`) and
collects forty scenarios in nine spec files. The journeys exposed a real console
defect that is now fixed - the publish-policy `Policy kind` select published no
options, so an operator could not publish a policy. The select now publishes the
four documented kinds and
`chain8-regulatory/tests/admin_ui.rs::every_select_field_publishes_options`
pins that every select field carries options.

Live run (2026-12-29): all forty scenarios in the nine spec files passed against
a freshly provisioned tenant (org/env, four enabled services, console instance,
staff operator) on the booted platform. The journeys drove out and fixed
several real defects along the way: the console had no `onGenerateRoute` so a
hash route change threw a Flutter router error; the admin UI page route was a
single-segment capture, so every two-segment form page (`assets/new`, `mints/new`,
`filings/new`) answered 404; `node.assets` and `node.accounts` used a global id
primary key, so the asset profile seed failed for every tenant after the first;
malformed `day` / `period_start` / `period_end` values reached the SQL date bind
and answered 500 instead of a 400 naming the field; the shared SDUI page host
called `setState` after an awaited load without a `mounted` guard; and the
console fixture navigated by assigning `location.hash`, which made Flutter push a
second shell and rewrite the address bar.

CHAIN8-3: the asset registry, reserve classes and regulatory registry are now
operator-provisioned, not only designed: the node admin surface registers an
asset row and transitions its status, and each service applies its embedded
deployment profile idempotently (`POST /v1/admin/assets/seed`,
`POST /v1/admin/classes/seed`, `POST /v1/admin/registry/seed`). The Canadian
profile (asset row, reserve classes, rule profile) lives in
[`design/jurisdiction-ca.md`](design/jurisdiction-ca.md) as data; `make -C
chain8-node build`, `make -C chain8-reserve build` and `make -C chain8-regulatory
build` pass at zero warnings. Acceptance evidence still requires a live
environment where the operator registers the asset and the registries.

CHAIN8-6, CHAIN8-8, CHAIN8-10 and CHAIN8-11 use the
[node execution contract](chain8-node/DESIGN.md) and `make -C chain8-node test`.
Local execution tests do not establish consensus, custody or bank settlement.

CHAIN8-16: the asset type is now a rule row the mechanism reads. `node.asset_types`
holds the six classified types (backing basis, redemption basis, mint evidence,
income class and denomination), the deployment profile seeds them, and an asset
row's rule must match its type's row. The node `Rules` carries the resolved backing
basis, redemption basis, mint evidence, income allowance and denomination; the
mint evidence reference is keyed on the evidence rather than a fixed bank ledger;
a rule with `redemption = none` refuses a redeem; the reserve pinned close and
valuation carry the backing basis; the regulatory close and breach count read
it; the issuer claim carries the payout basis; the reference currency is a wider
uppercase code and the denomination is per asset. The reserve and node profiles
seed the type rows; the console asset form publishes the type and basis selects
with declared options. The issuer claim read view carries the payout basis.

Unit coverage pins the rule in each service: `chain8-node` (rule-name round trip
and denomination bounds, an unknown basis or evidence refused, a long reference
code accepted, the six seeded type rows with the stablecoin keeping its rule, a
repeated type row refused, an asset row matching or departing from its type row,
a `redemption = none` rule refusing a redeem, the redemption basis setting the
gross, a quantity basis backing on supply times spot, the evidence reference
consumed once, an out-of-range denomination refused at genesis); `chain8-reserve`
(basis round trip and unknown-basis refusal, the required reserve on the declared
basis, the seed type row); `chain8-regulatory` (breach on the declared basis,
unknown-basis refusal); `chain8-issuer` (a claim projection accepting every
declared basis, refusing an unknown one, bounding the fee and a wider reference
code). `make test` passes across the SDK and the four services (unit, contract
and openapi drift) at zero warnings.

The console journeys add the type rule end to end: the node registers a
commodity asset by choosing the type and its backing, redemption and
mint-evidence selects and asserts the row carries the chosen rule; the reserve
pins a `nav` close and proves the verdict breaches below supply times the pinned
NAV and covers at it; the issuer refuses an undeclared payout basis and the read
view returns the basis. A live run after re-enrolling the vertical (a fresh
`chain8` database with the new table and columns) passed the full suite, and the
console driver now scrolls an off-screen field, submit button and row action into
view before typing or clicking.

## Umbrella story

| ID | Story | Est | Source |
|---|---|---|---|
| CHAIN8-1 | **Implement the chain8 vertical at its target state.** Land `chain8-node`, `chain8-issuer`, `chain8-reserve`, and `chain8-regulatory`, the `chain8-sdk` facade, and `chain8-e2e`, each with its `README.md`, `DESIGN.md`, and `BUSINESS.md` beside the code, at the design of record: a permissioned account-based deterministic state-machine chain (BFT finality, no reorg past finality, state root per height); the four protocol operation families with fail-closed validation (transfer, mint, redeem, admit/deny/freeze, close); a stablecoin asset registry with a per-asset redemption fee cap and no yield; admission bound to a KYC-verified legal entity and residency; the reserve ledger and the daily par test pinned at the day-close block height; a jurisdiction rule profile driving the filing, incident and significant-change notices, policies, complaint timers and retention horizon; no Ethereum, no EVM, no Solidity, no public base layer; post-quantum signatures with no classical fallback; the key boundary (no private key in any table, config, log, or artifact). The bank8 edges are one-way public API calls (fiat postings and the business date, fiat payouts on the domestic and cross-border schemes). No platform change is required: the timers and workflows reuse Sentin8:Cron and Sentin8:Flow. Owner decisions to record before the services land: the key boundary implementation (HSM/KMS), the confidentiality model (`chain8-technical-design.md` section 7), and the initial validator set. | L | `DESIGN.md` sections 1-8, `design/chain8-technical-design.md` sections 1-8, `design/stablecoin-regulatory-design.md` sections 1-6 |

<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Asset types

> Status: design of record for the asset-type classification of Chain8.
> Group architecture: `chain8/DESIGN.md`. Issuer, reserve and regulatory
> mechanism: [stablecoin-regulatory-design.md](stablecoin-regulatory-design.md).

## 1. Scope & Context

Chain8's mechanism is **asset-generic**: every operation names an
`asset_id` and validation reads the `node.assets` row. That is what lets a
second *stablecoin* be an asset registry row plus its reserve and regulatory
configuration, with no release (group invariant 10).

That is not the same as being **asset-class-generic**. Three rules are
written into the current mechanism as constants, not as asset
configuration:

1. the **backing test** is `supply * par + reserved <= eligible value`
   (`chain8-reserve/src/lib.rs`, `Close::new`; the node's `Mint` arm and the
   regulatory filing's breach count repeat the same multiplication);
2. the **redemption basis** is at par, 1:1 in the asset's reference
   currency (`chain8-node` `Redeem`; `chain8-issuer` `Claim`; group
   invariant 4);
3. a **mint carries a fiat posting** from Bank8:Ledger (`chain8-node`
   `Mint { ledger, posting, snapshot }`; `issuer.funding`,
   `issuer.mint_receipts`; group invariant 1); and the asset's money is
   `CHAR(3)` with integer units and no per-asset decimals.

This document fixes the **asset-type taxonomy** and the per-type
behaviour that the four services read, so that an asset class beyond a
stablecoin is configuration plus a rule row, never a code branch.

Every asset type names a **rule profile**: the same mechanism already
carries a jurisdiction rule profile (`regulatory.rule_profiles`), a reserve
class set (`reserve.classes`) and an asset `rule_version`; the asset type
is the asset-side half of that profile.

## 2. The classification

An asset type is **not a label**. Two assets of the same type are
indistinguishable to the mechanism, so the type is the tuple of four
answers the mechanism must get from data:

| Axis | Values | Where the mechanism reads it |
|---|---|---|
| **Backing basis** | `par` (fixed per-unit par), `nav` (net asset value per unit), `quantity` (physical/commodity units) | reserve test, node mint cap, regulatory breach |
| **Redemption basis** | `par` (1:1 in the reference currency), `nav` (at net asset value), `in_kind` (delivery of the underlying), `none` (no protocol redemption; transfer only) | node `Redeem`, issuer claim/payout |
| **Mint evidence** | `fiat_posting` (Bank8:Ledger settled posting), `subscription` (cash subscription into the fund), `custody_attestation` (vault/bar custody), `in_kind_deposit` | node `Mint`, issuer intake |
| **Income** | `none` (no distribution), `distribution` (coupon/dividend/interest declared by the issuer's rule) | the no-yield invariant (see §6) |

Plus two denomination facts that are today constants: **`decimals`**
(0..18) and the **reference currency** (today `CHAR(3)`).

### The types

Ordered by distance from today's stablecoin behaviour. **#1 is the
current implementation and keeps its behaviour unchanged.**

| # | Type | Backing | Redemption | Mint evidence | Income | Notes |
|---|---|---|---|---|---|---|
| 1 | `stablecoin` | par | par | fiat posting | none | **current behaviour**; includes e-money / deposit tokens (same shape: a 1:1 claim on a reference currency) |
| 2 | `tokenised_fund` | nav | nav | subscription (cash in) | distribution optional | money-market / deposit fund; the reserve/attestation model fits; NAV from the asset's valuation |
| 3 | `tokenised_bond` | nav | at maturity (par) or nav | subscription | distribution (coupon) | adds maturity, coupon schedule and a maturity redemption path; **forces the income decision** |
| 4 | `tokenised_equity` | nav | nav | subscription | distribution optional | fund share / equity; investor-eligibility gate on admission |
| 5 | `commodity` | quantity (spot value) | in_kind or cash at spot | custody attestation (bars/vault) | none | physical backing; spot price in the valuation |
| 6 | `tokenised_receivable` | nav | on receivable settlement | asset-level evidence | distribution optional | invoice/receivable; settlement at maturity |

The three MiCA buckets are the regulatory frame this maps onto: an
**e-money token** is #1; an **asset-referenced token** is also #1 (the
reserve basket is the asset's eligible class set); **other crypto-assets**
beyond those are *not* in this taxonomy - a utility or unbacked token has no
backing basis to test and is out of scope by construction (see §7).

## 3. Behaviour per type

### 3.1 Backing test

Today: `required = supply * par (+ reserved)` and a valuation is
`breached` when `eligible < required`. Per type:

| Type | Required | Valuation input |
|---|---|---|
| `stablecoin` | `supply * par + reserved` | custodian positions, market value |
| `tokenised_fund` | `supply * nav` | fund NAV per unit from the asset's valuation |
| `tokenised_bond` | `supply * price` (clean + accrued) | price per unit |
| `tokenised_equity` | `supply * nav` | NAV per unit |
| `commodity` | `supply * spot` | spot price per unit × quantity |
| `tokenised_receivable` | `supply * nav` | receivable value per unit |

So the reserve `Close` pin carries the **basis** and the **per-unit value**
of that basis, not a fixed `par`. A stablecoin's `par` is the per-unit
value of its basis; a fund's NAV is a per-unit value published by its
valuation and pinned at the same day-close height, exactly as the par is
pinned today. The invariant "same pinned height, no netting across
assets" is unchanged.

### 3.2 Redemption

Today: at par, on request, no minimum, fee capped, within the asset's
rule window; the clock state is a field on the claim; a failed payout is
retried within the window.

Per type the **basis** changes, not the mechanism:

- `par` - 1:1 in the reference currency (stablecoin, e-money token).
- `nav` - the gross redemption value is `units * the pinned per-unit
  value`, not `units * par`; the fee cap remains the asset's cap in basis
  points of the gross, so the fee test is unchanged.
- `in_kind` - the payout leg is a delivery of the underlying (a custody
  transfer at the custodian), not a fiat transfer; the payout record's
  evidence names the delivery reference.
- `at maturity` (bond) - the redemption window is the maturity date from
  the asset's rule; a pre-maturity redemption is at NAV if the asset's
  rule allows it.

The claim, clock, fee cap, daily limit and reconciliation state machine
don't change: only the **gross** computation and the **payout leg**
evidence do.

### 3.3 Mint evidence

Today: a mint cites a reserve attestation and a fiat posting from
Bank8:Ledger, both verified before sign, and the node enforces a per-asset
`funding` set keyed `(ledger, posting)`.

| Type | Evidence the rule requires |
|---|---|
| `stablecoin` | fiat posting (Bank8:Ledger) + reserve attestation |
| `tokenised_fund` | cash subscription posting + fund-unit attestation |
| `tokenised_bond` | subscription posting + issuance record |
| `tokenised_equity` | subscription posting + share issuance record |
| `commodity` | custody attestation (vault/bar) + custody reference |
| `tokenised_receivable` | the receivable assignment evidence |

The node's mint validation compares the supply against the backing the rule
defines, and the evidence reference the rule requires must be present and
consumed once (the existing funding-uniqueness rule generalised to an
evidence reference per kind).

### 3.4 Denomination

A per-asset **`decimals`** and a wider reference code replace
`CHAR(3)` + integer units everywhere (asset row, reserve close,
issuer claim/payout). A stablecoin today is `decimals = 0` against a
`CHAR(3)` currency; a fund is typically `decimals = 6`; a bond `2`.

## 4. What does not change

- The ledger: accounts, balances, admission, freeze, fee cap, deterministic
  state root, append-only history.
- The reserve ledger's rows: `reserve.classes` per asset, the pinned close,
  the valuation revisions and the per-asset eligible class set.
- The regulatory surfaces: jurisdiction/regulator/rule profile/return
  template/obligations are rows; the filing period, complaint clocks and
  retention horizon come from the jurisdiction rule profile.
- The console, the service registration and the e2e suite (they are
  asset-generic; the seed profiles gain a type row per asset).

## 5. Mapping to the current corpus

The **type** is a rule-profile row (`node.asset_types`, keyed per environment
by the type name) carrying the resolved backing basis, redemption basis, mint
evidence, income class and denomination; `node.assets` carries the resolved
values on the asset row itself so a protocol decision reads one row and never
joins. The stablecoin type is the default so the current seed profile (`CAD8`,
`par = 1`, `CAD`) is unchanged in behaviour:

| Current field / constant | Becomes |
|---|---|
| `node.assets.par > 0` | the `par` basis value of the type's backing; the rule profile says whether it is `par` or `nav` |
| `required = supply * par + reserved` (node, reserve, regulatory) | read the type's backing basis and per-unit value |
| `CHAR(3)` currency (`node.assets`, `reserve.closes`, `issuer.claims`, `issuer.payouts`) | a reference code of the type's width plus `decimals` |
| `Mint { ledger, posting, snapshot }` (fiat posting) | the evidence reference of the type's mint rule |
| `Redeem` / `Claim` `gross = units * par` | the type's redemption basis |
| group invariant 4 (at par) | "at the asset's redemption basis" |
| group invariant 6 (no holder yield) | "no distribution unless the asset's rule profile declares the income class" (§6) |
| group invariant 1 (mint carries a fiat posting) | "mint carries the evidence the asset's rule requires" |

## 6. The income invariant

Group invariant 6 today reads "No holder yield - the asset definition
carries no rate; no operation credits interest." A bond pays a coupon and
a fund may distribute income; that is the asset class's defined payment,
not a yield credited by the chain.

The line is drawn at the **asset type's rule profile**:

- the chain exposes a per-asset **income class** with a declared
  distribution schedule, applied only to types whose rule profile sets
  `income = distribution`;
- an operation may credit that declared distribution; it may still never
  credit interest on a *balance* outside the schedule, and a type whose
  rule sets `income = none` (the stablecoin) keeps today's no-yield rule
  exactly.

## 7. What is out of scope

- **Unbacked / utility tokens** - no backing basis exists to test; the
  reserve test has nothing to compare. Not a Chain8 asset type.
- **Derivatives** - payout depends on an external index, not on a
  per-unit backing value pinned at a day-close height.
- **Cross-asset settlement** - a transfer moves one asset (group DESIGN
  §10); asset-to-asset exchange is a separate operation with its own
  reserve and regulatory consequences.
- **Yield-bearing balances as a product** - a protocol rate on a holding
  remains excluded; only the issuer's declared distribution per type is
  the exception, and only for a type that declares it (§6).

## 8. Implementation sequence

The design is settled before code:

1. **Amend the invariants** in `AGENTS.md` (1, 3, 4, 6, 10),
   `DESIGN.md` §8, `BUSINESS.md` §3.1/§3.3 - they are the contract.
2. **Add the type rule row** (`node.asset_types`; the resolved `backing_basis`,
   `redemption_basis`, `mint_evidence`, `income_allowed`, `decimals` on
   `node.assets`, plus `reserve.asset_types` and the claim `payout_basis`) in
   the service `init.sql` schemas; re-run init (greenfield, no migration code).
   Widen the reference code from `CHAR(3)` to an uppercase `TEXT` code.
3. **Thread the declared basis through the four arithmetic sites** - node
   `Mint` and `Redeem`, reserve `Close::new` and the valuation path,
   regulatory `Filing::generate` - and `par` becomes the per-unit value of the
   type's basis.
4. **Generalise mint evidence and the redemption payout leg** per type: the
   evidence reference is keyed by the evidence kind, and a rule with
   `redemption = none` refuses a redeem.
5. **Seed the type rows** in the node and reserve deployment profiles, and make
   an asset row's rule match its type row.

The `stablecoin` type is the current behaviour and keeps it: the other types are
seeded as rule rows and resolved on the asset row, while the type-specific
payout machinery (an in-kind delivery, a maturity window) remains a later
step. A new stablecoin is another `node.assets` row against the stablecoin
type - no release, no schema change.

# Stablecoin Issuer, Reserve, and Regulatory Design

> Status: design of record for `chain8-issuer`, `chain8-reserve`, and
> `chain8-regulatory`. Group-level architecture: `chain8/DESIGN.md`.

## 1. Scope & Context

A **stablecoin** on Chain8 is a registered asset: an issuer, a reference
currency, a par value, a reserve basket, a fee cap, and the regulatory
obligations of its jurisdiction. The mechanism is **asset generic** and
**jurisdiction generic**, so a second stablecoin (another reference
currency, another issuer, another reserve basket, another jurisdiction) is
configured as an asset record plus a jurisdiction profile, not coded.

The issuer is the regulated entity; the chain is the settlement rail.
This design covers the services that face the regulator, the custodian,
and the fiat rail, and the obligations they must make true by
construction rather than by procedure.

Regulator names, jurisdiction rows and the rule profile (deadline windows,
retention horizon, reserve classes, language rule) are **runtime registry
data** (`regulatory.jurisdictions`, `regulatory.regulators`,
`regulatory.rule_profiles`, `regulatory.return_templates`), provisioned at
enroll - never code constants. This mirrors the bank8 reporting registry
precedent.

One seeded jurisdiction profile ships as configuration in
[jurisdiction-ca.md](jurisdiction-ca.md); it is data a Canadian deployment
loads, not a property of the chain.

### Asset record

Every mechanism in this design reads one row per asset:

| Field | Meaning |
|---|---|
| `type` | The asset type: the backing basis, redemption basis, mint evidence and income class the mechanism reads ([asset-types.md](asset-types.md)). `stablecoin` is the current type |
| `code` / `reference_currency` / `decimals` | The asset's identity and denomination (configuration) |
| `par_value` | The per-unit value on the type's backing basis (par for a stablecoin, net asset value for a fund) |
| `fee_cap` | The redemption fee ceiling the protocol enforces for this asset (configuration) |
| `issuer_authority` | The key reference that may `mint` and sign control operations |
| `reserve_eligibility` | The eligible-asset set for that asset's reserve |
| `jurisdiction` / `regulator` | The regulator row that governs the asset's reporting; the asset's jurisdiction rule profile sets its deadlines and retention horizon |
| `status` | `draft` -> `active` -> `suspended` / `retired` |

A future stablecoin is another row: its own reference currency, its own
reserve account, its own regulator and return templates, its own
authority. A different **asset type** is the same row with a different type
rule - the backing basis, redemption basis and mint evidence change, the
mechanism does not ([asset-types.md](asset-types.md)). No branch in the node, the issuer, the reserve, or the
regulatory service tests for a hardcoded asset code.

## 2. The issuer (`chain8-issuer`)

**Mint.** A mint for an asset requires two references and fails closed
without either: a **reserve attestation** from `chain8-reserve` (the
custodian attestation covering the amount, for that asset) and a
**settled fiat posting** from Bank8:Ledger (in the asset's reference
currency). The issuer checks both against the owner APIs, signs the
`mint` operation with the asset's issuer authority key, submits it to
the node, and records the receipt. A mint is never issued "against a
promise" - the attestation and the posting exist first.

**Redemption.** A holder request for an asset opens a redemption claim:
the burn is submitted to the node, the claim clock starts (`three
business days` from the request), the fee is validated against the
asset's cap, and the fiat payout is submitted through Bank8:Payments on
the rail for the asset's reference currency (the domestic scheme for
CAD, `sepa_ct` / `sepa_instant` for EUR, `cross_border` for another
currency). The claim moves `requested -> payout_pending -> settled`
only when the bank8 posting confirms. A failed payout is retried within
the window; if the window is exhausted the claim is escalated and the
burn stands (the holder is owed fiat, the supply is already reduced).
There is **no minimum amount**.

**Daily limit.** During a reserve-market liquidity shortfall for an
asset the issuer may limit that asset's daily redemption amount only
under approved rules. Record the evidence, disclosure and expiry. Keep
the original deadline visible and escalate any miss. Record initiation
and confirmed settlement separately; reconcile unknown outcomes before retry.

**Fee disclosure.** Starting or increasing fees requires seven days' notice on the
issuer's website before it takes effect.

## 3. The reserve (`chain8-reserve`)

**Eligible assets.** Per the asset's reserve eligibility set, which the
asset row and its jurisdiction profile name (the seeded profile in
[jurisdiction-ca.md](jurisdiction-ca.md) lists its classes). Reserve
assets are not encumbered; the short-term repo used solely to meet
redemptions is the one permitted exception.

**Qualified custodian.** Per the asset's rule and jurisdiction profile;
reserve assets are segregated and bankruptcy remote, not part of the
issuer's or the custodian's estate. **Different stablecoins are held in
separate reserve accounts.**

**The daily backing test.** At the end of each day, **per asset**, the
reserve market value (read from that asset's custodian attestation) must
be **equal to or greater than** the backing requirement of that asset's
outstanding supply - `supply * par + reserved` for a stablecoin, the
type's per-unit value times supply for a net-asset-value or spot-backed
type ([asset-types.md](asset-types.md) §3.1). The supply is read at the **day-close block
height**, never at "now", and the reserve value is taken at the same
instant. The check records the height it used; a breach emits
`chain8:reserve:par:breached` for that asset and blocks that asset's
next mint until the reserve is restored. A surplus in one asset's
reserve never offsets another asset's shortfall.

## 4. The regulator surfaces (`chain8-regulatory`)

| Obligation | How it is made true |
|---|---|
| Periodic report with a certified accountant statement | A filing run per asset, regulator, and period reads the asset's par checks and supply at each day-close height, records the accountant statement reference (the accounting standard the asset's rule accepts), the issued-to and redeemed-from counts for persons in the asset's jurisdiction, the custodian names, and the complaints summary |
| Report publication | Generate a separate public artifact in the languages the jurisdiction requires from an approved allowlist; never publish the private filing directly |
| Incident notice | Submitted without delay on occurrence with a description and impacts, and a follow-up update after measures are taken |
| Significant-change notice | Submitted with the category's window from the jurisdiction rule profile (`regulatory.rule_profiles`); no window is a code constant |
| Policies | Governance, risk management, data security, recovery-and-resolution: written, a responsible senior officer, the profile's review cadence, plain-language summaries in the required languages on the website; risk and data-security policies independently reviewed on the profile's cadence; a code of conduct and a complaints procedure |
| Complaints | A form on the website; acknowledged and resolved within the profile's complaint clocks; corrective measures recorded |
| Records | Retained for the profile's retention horizon after the record stops demonstrating current compliance, protected against loss, falsification, and unauthorized access |

A policy may cover one asset or every asset in a deployment; the record
carries the asset scope so a regulator's view stays unambiguous.

## 5. Cross-service flows

The issuer, the reserve, and the regulator service never touch another
service's tables. The bank8 edges are one-way public API calls:

- `chain8-issuer -> bank8-ledger` (worker verifies a settled posting and
  obtains business calendar inputs; daily reserve closes include holidays).
- `chain8-issuer -> bank8-payments` (`POST /v1/transfers` on the
  asset's reference-currency scheme) for the fiat payout.
- `chain8-reserve -> custodian` (attestation fetch, secret-reference
  credential).
- `chain8-regulatory` reads `reserve.par_checks` through the reserve
  service's owner API, never its tables.

## 6. Invariants

1. A mint has both a reserve attestation and a settled fiat posting,
   for that asset.
2. The daily par test pins supply at the day-close height, per asset;
   no netting across assets.
3. A reserve breach blocks that asset's next mint.
4. Redemption is at par, no minimum, within the asset's rule window, fee
   at or below the asset's cap.
5. No yield tied to holding any asset.
6. The published copy contains only approved public fields.
7. Records are retained for the jurisdiction's retention horizon after they
   stop demonstrating current compliance; the horizon is a rule profile row.
8. Every mechanism reads the asset row and, for deadlines, the jurisdiction
   rule profile; a new stablecoin or jurisdiction is configuration, not a
   release.

<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Jurisdiction profile - Canada

> One seeded jurisdiction profile, as configuration. The mechanism is
> jurisdiction-agnostic; this document is the data a Canadian deployment loads
> into the runtime registry (`regulatory.jurisdictions`,
> `regulatory.regulators`, `regulatory.rule_profiles`,
> `regulatory.return_templates`, `regulatory.filing_obligations`). Nothing in
> the node, issuer, reserve or regulatory service names this jurisdiction.
>
> Each service carries its share of the seed as data: `chain8-node/seed/profile.json`
> (asset rows), `chain8-reserve/seed/profile.json` (reserve classes) and
> `chain8-regulatory/seed/profile.json` (jurisdictions, regulators, rule
> profiles, return templates and obligations). An operator applies them
> idempotently through the console (`POST /v1/admin/assets/seed`,
> `POST /v1/admin/classes/seed`, `POST /v1/admin/registry/seed`); the node asset
> row also has an explicit register form and status transitions. The seed is a
> starting profile, not a hardcoded rule: a second jurisdiction or a second asset
> is another profile row, not a release.

## 1. Status

The [Bank of Canada overview](https://www.bankofcanada.ca/core-functions/retail-payments-supervision/stablecoins/)
distinguishes the Act from the [proposed regulations](https://gazette.gc.ca/rp-pr/p1/2026/2026-10-24/html/reg1-eng.html).
Treat sections 3-4, 13-18 and 19-33 of the proposal as design inputs, not
proof of current law, registration or compliance. Require legal approval of
commencement, issuer eligibility, payment-provider scope, business calendar,
reporting population and publication fields. In particular, proposed 29(2) and
29(3) refer to different paragraphs of Act section 46(1). Block publication
until the exclusion is confirmed.

## 2. Rule profile row

`regulatory.rule_profiles` carries one row per `(jurisdiction, rule_version)`.
A Canadian deployment seeds:

| Field | Value |
|---|---|
| `complaint_ack_days` | 7 |
| `complaint_resolution_days` | 30 |
| `fee_notice_days` | 7 |
| `standard_change_days` | 7 |
| `data_change_days` | 30 |
| `location_change_days` | 60 |
| `annual_review_months` | 12 |
| `independent_review_months` | 36 |
| `retention_months` | 60 |

The service reads every window and horizon from this row; a missing profile
fails closed rather than defaulting to these values.

## 2a. The seeded asset row

`node.assets` carries one row per registered stablecoin. A Canadian deployment
seeds one asset row as its starting profile:

| Field | Value |
|---|---|
| `asset_id` | 1 |
| `code` | `CAD8` |
| `currency` | `CAD` |
| `par` | 1 |
| `fee_cap_bps` | 100 |
| `issuer_authority` / `reserve_authority` | key identifiers resolved by Sentin8:Keys; a deployment supplies its own, never key material |
| `rule_version` | 1 |
| `status` | `draft` until the operator activates it |

A second stablecoin is another asset row, another reserve-class set and its own
regulatory configuration - not a release. The asset row is seeded
(`chain8-node/seed/profile.json`) and can also be registered through the
console.

## 3. Obligations carried by the profile

| Obligation | How the row makes it true |
|---|---|
| Periodic report with a certified accountant statement | A filing run per asset, regulator and period records the certified accountant statement reference (the accounting standard the jurisdiction accepts), the issued-to and redeemed-from counts for persons in the asset's jurisdiction, custodian names, and the complaints summary |
| Report publication | Generate a separate public artifact in the required languages from an approved allowlist; never publish the private filing directly |
| Incident notice | Submitted without delay on occurrence with a description and impacts, and a follow-up update after measures are taken |
| Significant-change notice | Submitted with the category's window from the profile |
| Policies | Governance, risk management, data security, recovery-and-resolution: written, a responsible senior officer, the profile's review cadence, plain-language summaries in the required languages on the website |
| Complaints | A form on the website; acknowledged and resolved within the profile's complaint clocks; corrective measures recorded |
| Records | Retained for the profile's retention horizon after the record stops demonstrating compliance, protected against loss, falsification and unauthorized access |

## 4. Reserve classes

The asset's reserve classes are named rows in `reserve.classes`, one row per
`(asset, class id)` with a code, a label and whether the class is eligible. A
Canadian deployment seeds four eligible classes per asset
(`chain8-reserve/seed/profile.json`):

| Class id | Code | Label |
|---|---|---|
| 1 | `demand-deposits` | Demand deposits |
| 2 | `government-debt-le-3m` | Debt securities issued by a government maturing in three months or less |
| 3 | `money-market-funds` | Money-market funds invested in the asset's reference currency or in eligible assets |
| 4 | `reverse-repos-1d` | Assets acquired under one-business-day reverse repurchase agreements |

The pinned close takes the asset's eligible class set from these rows and a
valuation position must name one of them. An asset with no eligible class
cannot be pinned.

The qualified custodian is a financial institution incorporated under an Act
of Parliament or a provincial legislature; reserve assets are segregated and
bankruptcy remote, not part of the issuer's or the custodian's estate.

## 5. Language rule

Public copy carries one approved caption per language the jurisdiction
requires (English and French for Canada). The caption list is variable length:
`PublicCopy` holds a `Vec<String>` per field, and the return template names
the required languages for the `(jurisdiction, asset, version)`.

## 6. What is not configuration

No value in this document is hardcoded in a Chain8 service. A second
jurisdiction is another profile row, another jurisdiction row, another return
template, and its own reserve classes and language rule - not a release and
not a code branch.

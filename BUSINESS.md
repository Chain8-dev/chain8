<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Chain8 - Business Requirements & Functionality

> Autonomous, Quantum-Safe, Multi-Asset Settlement Chain

> Target requirements, subject to the [rule profile](design/stablecoin-regulatory-design.md).

> Audience: product owners, business analysts, and anyone evaluating what
> the chain8 vertical **does for the business**. For the overview read
> `README.md`; for wire-level detail read `DESIGN.md`. Per-unit BRDs live
> beside each service (`chain8-node/BUSINESS.md`, `chain8-issuer/BUSINESS.md`,
> `chain8-reserve/BUSINESS.md`, `chain8-regulatory/BUSINESS.md`,
> `chain8-sdk/BUSINESS.md`) - this document is the vertical rollup.

---

## 1. Business Purpose

- **A settlement rail for any regulated stablecoin.** Chain8 settles
  stablecoin balances between identified participants in seconds with
  deterministic finality, and composes bank8 one-way for fiat movement.
  Any jurisdiction is a configuration: the asset's rule profile carries
  its deadlines, reserve classes and language rule.
- **Asset-rule settlement.** Activation requires evidence of issuer
  registration and a 1:1 reserve of eligible high-quality liquid assets
  at a qualified custodian under the asset's rule, par redemption on
  request, no minimum, within the asset's rule window, a fee at or below
  the asset's fee cap, and no yield tied to holding.
- **Any future stablecoin is a new asset record, not a new release.** A
  stablecoin is a row in the asset registry: code, reference currency,
  par value, fee cap, issuer authority, reserve eligibility, status. A
  second asset (another currency, another issuer, another reserve
  basket) is configured, not coded.
- **Settlement that cannot be rolled back after the audit snapshot.**
  A finalized block is final; the daily end-of-day par test reads supply
  per asset at the day-close block height and the reserve market value at
  the same instant.
- **Controls at the protocol, not in a token contract.** Admission
  bound to a KYC'd legal entity with its residency, freeze and deny,
  authority-only mint, and a fee cap enforced at validation are
  operations of the state machine, not Solidity.
- **No Ethereum in the trust boundary.** No EVM, no Solidity, no public
  base layer, no second value asset, no public DeFi composability - the
  constraints a regulated issuer cannot take.

## 2. Business Scope (What the Vertical Provides)

| # | Capability block | What the business gets | Delivered by |
|---|---|---|---|
| 1 | Settlement chain | Account-based balances per registered stablecoin; deterministic BFT finality; the chain of record with a state root per height; no reorg past finality | `chain8-node` |
| 2 | Transfers | Move any registered asset between admitted accounts; frozen accounts blocked; counterparty-visible transfers | `chain8-node` |
| 3 | Asset registry | A stablecoin asset row (code, reference currency, par value, fee cap, issuer authority, reserve eligibility, status) - any stablecoin is a row with no release | `chain8-node`, `chain8-issuer` |
| 4 | Asset issuance | Authority-only mint per asset, gated by that asset's reserve attestation and a fiat posting | `chain8-node`, `chain8-issuer` |
| 5 | Par redemption | Redemption on request, no minimum, at par, within the asset's rule window, fee capped per the asset's cap; a daily limit permitted during a reserve-market liquidity shortfall, with disclosure | `chain8-issuer` |
| 6 | Account admission | One account per KYC'd legal entity, with residency recorded; admit, deny, freeze, unfreeze | `chain8-node` |
| 7 | Reserve and par test | Qualified custodian positions per asset (the asset's eligible reserve classes, per its rule profile); the daily end-of-day par test per asset at the day-close height; mint blocked on a breach; no netting across assets | `chain8-reserve` |
| 8 | Regulatory reporting | Periodic filing by issuer and regulator with asset schedules, accountant evidence, jurisdictional counts, custodians, distributors and complaint outcomes; separate approved public copy | `chain8-regulatory` |
| 9 | Notices | Incident notices without delay with the follow-up update; significant-change notices at the 7 / 30 / 60-day windows by category | `chain8-regulatory` |
| 10 | Policies and complaints | Governance, risk management, data security, and recovery-and-resolution policies: a responsible senior officer, yearly review, independent review of risk and data-security policies every three years, plain-language summaries in the required languages; complaint handling with 7-day acknowledgement and 30-day resolution | `chain8-regulatory` |
| 11 | Records | Five-year retention after the records stop demonstrating current compliance; protection against loss, falsification, and unauthorized access | `chain8-regulatory` |
| 12 | Integration | `chain8::` SDK facade; bank8 public APIs for fiat movement; BFF-proxied apps; events on the Bus for bank8, bill8, and openfin8 consumers | `chain8-sdk` |

**What the service does NOT own (business boundary)**

| Out of scope | Owner |
|---|---|
| Fiat accounts, fiat postings, the business date | Bank8:Ledger |
| Fiat payout rails (domestic and cross-border) | Bank8:Payments |
| Identity, sign-in, MFA, consent, JWKS | Sentin8:Auth |
| Long-running multi-step workflows | Sentin8:Flow |
| Scheduling of the day close, monthly report, and notice clocks | Sentin8:Cron |
| Customer-authored policy functions | Sentin8:Func |
| Object storage of report and statement artifacts | Sentin8:Storage |
| The custodian's accounts and market data | The qualified custodian (external) |
| Customer identity verification (KYC execution) | The issuer's KYC provider and Bank8:Compliance records |
| Merchant acceptance UI | bill8 |

## 3. Business Capabilities

### 3.1 The asset registry and its types

| Capability | Business rule |
|---|---|
| Asset definition | Each registered asset is an asset row: type, code, reference currency (and decimals), par value, redemption fee cap, issuer authority key reference, reserve-asset eligibility set, status. The values are configuration; there is no rate or yield field. |
| Asset type | The row's type sets the backing basis, redemption basis, mint evidence and income class the mechanism reads: the `stablecoin` type (par backing, at-par redemption, fiat-posting mint evidence, no income) is the current behaviour; other types follow [design/asset-types.md](design/asset-types.md). |
| Add an asset | A new stablecoin is a new asset row plus its reserve and regulatory configuration. No release, no code branch on an asset code. A new asset type is a rule-profile row, not a release. |
| Authority-only supply | Only that asset's issuer-authority-signed mint or a holder-signed redeem changes its supply. No other operation creates or destroys the asset. |
| No yield | No operation pays interest or yield tied to holding an asset. A reward tied to a transaction is permitted; a reward tied to holding is not. The rule applies per asset. An issuer's declared distribution is permitted only for an asset type whose rule profile declares the income class ([design/asset-types.md](design/asset-types.md) §6). |
| No misleading representation | The asset is not legal tender, a deposit, or insured under a public deposit insurance system; the product surfaces must not say otherwise. |

### 3.2 Admission and control

| Capability | Business rule |
|---|---|
| One account per legal entity | An account is admitted only against a verified legal entity and its residency; the account carries the entity reference and a KYC evidence reference. |
| Admitted accounts only | A transfer to or from an account that is not admitted is invalid at execution. |
| Freeze and deny | The issuer can freeze an account (sanctions, court order, issuer risk) and deny an application; a frozen account cannot send or receive any asset. |
| Closed accounts | An account closes only at zero balance; closure keeps the record. |

### 3.3 Redemption and the three-business-day clock

| Capability | Business rule |
|---|---|
| At par, on request | Redemption is at 1:1 in the asset's reference currency. |
| No minimum | A request for any positive amount is valid. |
| Rule window | The issuer must complete the redemption within the asset's rule window of the request; the window is jurisdiction configuration. |
| Fee cap | A redemption fee above the asset's own fee cap is invalid at validation. A fee change requires the jurisdiction's notice window on the issuer's website. |
| Daily limit | During a reserve-market liquidity shortfall the issuer may limit the daily redemption amount; the limit is recorded with its reason and disclosed. |
| Clock state | The clock is a field on the claim, and a failed payout is retried within the window. |

### 3.4 Reserve and the daily par test

| Capability | Business rule |
|---|---|
| Eligible reserve assets | Per the asset's reserve eligibility set, as carried in its rule profile; the asset's row names the eligible classes. |
| Qualified custodian | The reserve is held at a qualified custodian under the asset's rule (the jurisdiction profile names the qualification); assets are segregated and bankruptcy remote. |
| End-of-day test | At the end of each day, per asset, the reserve market value is equal to or greater than the par value of that asset's outstanding supply. |
| Pinned height | The test reads supply at the day-close block height and the reserve market value at the same instant. |
| Breach | A breach blocks that asset's next mint until the reserve is restored and emits `chain8:reserve:par:breached`. |
| Separate accounts | Reserve assets for different stablecoins are held separately; a surplus in one asset's reserve never offsets another's shortfall. |

### 3.5 Regulatory surfaces

| Capability | Business rule |
|---|---|
| Periodic report | Include the certified accountant statement (the accounting standard the asset's rule accepts), issued and redeemed units by jurisdiction, custodians, distributors and complaint outcomes. Publish only approved fields in the languages the jurisdiction requires. |
| Incident notice | Given without delay on occurrence, with a follow-up update after measures are taken. |
| Significant-change notice | Given the jurisdiction rule profile's window before the change, by category (listed categories, personal/financial information categories, and the countries where data is stored or processed). |
| Policies | Governance, risk management, data security, and recovery-and-resolution policies, each in writing, with a responsible senior officer, the jurisdiction's review cadence, and plain-language summaries in the required languages on the website; risk-management and data-security policies get the independent review the rule profile sets. |
| Complaints | A complaint is acknowledged and resolved within the jurisdiction's complaint clocks; the complaint form is on the website. |
| Records | Kept for the jurisdiction's retention horizon after the record stops demonstrating current compliance; protected against loss, falsification, and unauthorized access. |

## 4. Business Events (Outbound)

| Event | When it fires |
|---|---|
| `chain8:node:asset:registered` | A stablecoin asset is added to the registry |
| `chain8:node:transfer:committed` | An asset transfer is finalized at a block height |
| `chain8:node:mint:committed` | A mint is finalized |
| `chain8:node:redemption:burned` | A redemption burn is finalized |
| `chain8:node:account:admitted` / `:denied` | An admission decision is finalized |
| `chain8:node:account:frozen` / `:unfrozen` | A freeze state change is finalized |
| `chain8:issuer:redemption:requested` | A holder requests redemption |
| `chain8:issuer:redemption:settled` / `:failed` | The fiat payout confirms or fails |
| `chain8:issuer:limit:changed` | A daily redemption limit is set or lifted for an asset |
| `chain8:reserve:par:checked` / `:breached` | The daily per-asset par test completes |
| `chain8:regulatory:filing:generated` / `:submitted` | A report is generated or submitted |
| `chain8:regulatory:incident:notified` | An incident notice is submitted |
| `chain8:regulatory:change:noticed` | A significant-change notice is submitted |
| `chain8:regulatory:complaint:received` / `:resolved` | A complaint enters or exits the queue |
| `chain8:regulatory:policy:published` | A policy or its summary is published |

**Inbound (consumed):** `bank8:payments:instruction:completed` (fiat
payout confirmation), `bank8:ledger:posting:created` (fiat posting
reference on mint). The asset registry, reserve classes and regulatory
registry are provisioned through the operator surface, not by a Bus consumer.

## 5. Business Rules & Invariants

1. Supply changes only by an authority-signed mint or a holder-signed
   redeem, per asset; nothing else creates or destroys an asset.
2. A mint requires both a reserve attestation reference and a settled
   fiat posting reference for that asset.
3. The daily par test reads supply at the day-close block height and the
   reserve market value at the same instant, per asset; a breach blocks
   that asset's next mint and no asset's surplus offsets another's
   shortfall.
4. Redemption is at par, on request, with no minimum, within the asset's
   rule window, with a fee at or below the asset's fee cap.
5. No yield or interest tied to holding an asset exists in any
   operation.
6. Only admitted, KYC'd accounts hold assets; a frozen account's
   transfer legs are invalid.
7. Deterministic finality: a committed block is final and history is
   append-only.
8. No private key is stored in any table, config, log, or artifact.
9. Records are retained for the jurisdiction's retention horizon after they
   stop demonstrating current compliance.
10. No Ethereum, EVM, Solidity, public base layer, or classical
    signature fallback.
11. Asset-agnostic mechanism: every rule reads the asset row; a new
    stablecoin is a new asset row, never a release.

## 6. Target-User Roles & Use Cases

| Role | What they do |
|---|---|
| Issuer operator | Registers an asset, admits accounts, mints against a reserve attestation, monitors the par test, files reports, handles complaints |
| Compliance officer | Reviews admission decisions, freezes and denies, reviews the daily breaches, signs the incident and significant-change notices |
| Custodian operations | Provides attestations and position data; holds the reserve per asset |
| Validator operator | Runs a node, signs blocks, participates in governance |
| Corporate treasurer | Holds, transfers, and redeems any registered asset for treasury and cross-border settlement |
| Merchant | Accepts a registered asset through bill8 checkout and settles to fiat |
| Fintech app developer | Uses the `chain8::` SDK through the BFF proxy; consumes the events |
| Regulator-facing officer | Publishes the periodic report per asset, the policy summaries, and the complaints procedure |

## 7. KPIs / Success Criteria

- **Finality latency** - a transfer is final in seconds, not minutes.
- **Par test** - every day ends, per asset, with reserve market value
  equal to or above the par value of that asset's outstanding supply; a
  breach blocks that asset's mint.
- **Redemption** - every claim settles within the asset's rule window; the
  fee never exceeds the asset's cap.
- **Audit trail** - every operation is in an append-only record with a
  state root per block; a replay produces the same root.
- **No yield** - zero interest or yield credits on any asset balance.
- **No key leak** - zero private keys in any table, config, log, or
  artifact.
- **Asset extensibility** - a second stablecoin is added as an asset row
  with no release.

## 8. Dependencies & Reliance on Other Services

| Dependency | What the business relies on |
|---|---|
| Bank8:Ledger | Fiat posting for a mint; the business date that defines the day close |
| Bank8:Payments | Fiat payout rails (domestic and cross-border) for redemption settlement |
| Bank8:Compliance | KYC records that back an admission decision |
| Sentin8:Auth | Identity, session, MFA, JWKS, workload identity |
| Sentin8:Keys | Platform signing boundary: ML-DSA-65 signatures by key reference over the canonical operation and precommit bytes |
| Sentin8:Bus | Durable change signals |
| Sentin8:Cron | Day close, monthly report, notice clocks, retention sweep |
| Sentin8:Flow | Multi-step approval workflows where a case needs one |
| Sentin8:Storage | Report, statement, and policy-summary artifacts |
| Sentin8:Sys | Audit ingest, environment and organization truth |
| Qualified custodian | Reserve positions and attestations |

## 9. Acceptance Criteria

1. A holder can transfer a registered asset to another admitted account
   in seconds with deterministic finality.
2. A mint without a reserve attestation or without a settled fiat
   posting is refused, per asset.
3. A redemption of any positive amount is accepted at par, with a fee
   at or below the asset's cap, and settles within the asset's rule window.
4. A frozen account cannot send or receive any asset.
5. The daily par test records supply at the day-close height and the
   reserve market value at the same instant, per asset, and a breach
   blocks that asset's next mint.
6. A no-yield check finds no interest or yield operation on any asset.
7. The periodic report is generated with its accountant statement
   reference and the issued-to / redeemed-from counts for the asset's
   jurisdiction.
8. An incident notice can be submitted without delay and a
   significant-change notice carries its window and due instant.
9. A complaint is acknowledged and resolved within the jurisdiction's
   complaint clocks.
10. No private key appears in any table, config, log, or artifact.
11. A replay of the committed operations reproduces the same state root
    at every height.
12. A second stablecoin is added by an asset registry row plus its
    reserve and regulatory configuration, with no release and no code
    change.

## 10. Open Business Questions

- **Confidentiality** - how much of a corporate balance and
  counterparty set the validator set sees is not fixed (see
  `DESIGN.md` §10 and the technical design §7).
- **Closed-loop** - this design is the registered-issuer perimeter, not
  the closed-loop instrument that falls outside the Act; a separate
  product decision if that perimeter is ever wanted.
- **Interoperability** - API and SDK only today; a bridged
  representation on another chain is a new legal scope.
- **Validator set and upgrade authority** - an owner decision recorded
  as runtime data.
- **Assessment fee schedule** - regulator fee tiers are registry data,
  not this design.
- **Asset admission governance** - who may add a new stablecoin to a
  deployment, and what approval an operator needs, is an owner decision;
  the mechanism is the asset registry row.
- **Cross-asset settlement** - an atomic asset-to-asset exchange is not
  in this design; a transfer moves one asset at a time.

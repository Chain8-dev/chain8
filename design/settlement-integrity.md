<!--
SPDX-FileCopyrightText: Copyright Logically Magic Inc. <hello@logicallymagic.com>
SPDX-FileCopyrightText: Copyright Hamid Jahanzad <Hamid@Jahanzad.com>
SPDX-FileCopyrightText: Copyright Contributors to the Chain8
SPDX-License-Identifier: Apache-2.0
-->

# Chain8 - Settlement integrity and concept assessment

## 1. Decision and trust boundary

**Conditionally viable.** Independent institutions can agree on a final
ordering of signed instructions without giving one writer control. They
cannot establish the existence of external reserves or the finality of a
bank posting by voting. The custodian attests value, the issuer verifies
fiat evidence and owes redemption, and validators enforce the recorded
limits. If independent governance is unnecessary, use an audited ledger.
If validators must not see balances, full replication is unsuitable.

An asset stays in draft until the operator and issuer approve the rule
version, custody agreement, payout rail, legal perimeter, signing boundary
and validator data access. Record the evidence references and effective
height. Separate issuer environments never share accounts or authority.
Suspension stops mint and transfer, not servicing of claims. Retirement
requires zero supply and no open claims.

## 2. Execution contract

Node owns balances and supply. Each signed instruction binds protocol
version, chain, environment, asset, rule version, actor, next sequence,
expiry height and the entire body. Commit the sequence only on success.
Reject unknown fields or versions, overflow, negative fees, insufficient
funds and invalid signatures. Use checked integer units; require an exact
positive fiat minor-unit equivalent for the smallest asset unit. The fee
ceiling is `floor(gross_minor * cap_bps / 10000)`; pay `gross_minor - fee`.
Transfers conserve supply. After each block, per asset, the balance sum
equals cumulative mints less cumulative burns, starting at zero.

Replay uses only ordered inputs and committed state. Include sequences,
consumed funding IDs, outstanding claims, reserve limits, rule versions,
validator epochs and account state in the canonical root. Never use a
live API, local time or a mutable cache to validate a block.

## 3. Backing and mint authorization

Reserve signs a versioned snapshot per asset with currency, segregated
account, eligible value, as-of instant, validity interval, evidence digest
and reconciled payout IDs. Node accepts only increasing versions from the
registered authority. A close expires the preceding mint permission;
require a passing close (or approved opening snapshot at zero supply).
Missing, stale or breached evidence disables mint. Only a newer verified
restoration can reopen it. A delayed event cannot revoke an already final
mint: bound exposure with short validity and block issuance on feed gaps.

Issuer verifies the settled credit to its designated account, payer,
beneficiary, currency and exact gross amount. Its signature binds these
facts, the immutable posting identity and the current snapshot version.
Node consumes `(env_id, ledger_id, posting_id)` once across assets and
checks `par(supply + proposed_units) + reserved_claims <= eligible_value`
against sequential block state. A posting is evidence, not extra reserve
value. Reject invalid recipients. Record funded but unminted orders for
reconciliation; refund only after proving the mint cannot still finalize.

## 4. Redemption and recovery

Issuer durably records the original request, calendar version, due instant,
holder-authorized payout reference and claim ID before dispatch. Node
requires the issuer receipt and holder signature. A final burn creates
one immutable claim and reserves its gross par value atomically. No fiat
is sent on mere submission. Issuer rebuilds missing projections from burn
events and matches beneficiary, amount, currency and reference before
marking a claim settled. Raw bank details stay outside consensus.

Use the claim ID as the stable rail key. On timeout query by that key;
never issue a second instruction while the first outcome is unknown.
Escalation preserves the debt, deadline and burn. Release reserved value
only in a newer snapshot accounting for the debit and matched settlement,
once per claim. Neither a timeout nor an exception resets the clock.

## 5. Close and reporting

For each calendar day, including non-banking days, commit a close marker
for the configured cutoff and zone before accepting next-period activity.
Bind environment, asset, period, cutoff, finalized height, root, supply,
par and matching custodian valuation. Missing or mismatched inputs mean
`incomplete`, never a pass. Retry that period; retain every correction.
Compare eligible value with par of all circulating units independently
per asset. Reconcile open claims separately per section 3. Preserve
purchase and redemption residency evidence for jurisdictional counts;
current residency alone cannot reconstruct the reporting population.

## 6. Acceptance scenarios

| Scenario | Required observation |
|---|---|
| Supply 90, backing 100, two mints of 6 at unit par | At most one commits, even with distinct funding IDs |
| Supply 100, backing 100, burn 20 | Supply 80 and reserved 20; no new mint capacity. After payout and reconciled backing 80, capacity remains zero |
| Gross 99 then 100 minor units at 100 basis points | Maximum fees 0 then 1; one unit above either fails |
| Lost payout response, duplicate burn event, worker restart | One burn, one confirmed payout, original deadline |
| Equal aggregate surplus and deficit across assets | Deficient asset breaches independently; missing close blocks mint |
| Validator partition and restart during a round | No conflicting finality; recovered nodes replay identical roots |

These are acceptance oracles, not measured results. Production requires
independent consensus review, rail contract tests, recovery drills and
measured finality under the intended validator topology.
# Chain8 - Settlement Chain Technical Design

> Status: design of record for `chain8-node` and the chain state machine.
> Group-level architecture: `chain8/DESIGN.md`.

## 1. Scope & Context

The settlement chain is a **permissioned, account-based, deterministic
state machine**: identified validators order and commit operations, a
committed block is final, and the same ordered transactions always
produce the same state root. There is no EVM, no Solidity, no public
base layer, and no native value token.

This document covers the four mechanisms the rest of the group depends
on: the account model (§2), consensus and finality (§3), the state and
block model (§4), and the protocol operations and their validation
(§5). The key boundary is §6. The confidentiality model is §7 and is
recorded as an open question - it is the one design point not fixed by
the regulatory text.

## 2. Account model

An **account** is the chain's addressable balance holder. It is not a
public-key address space: every account maps one-to-one to an admitted
legal entity, carries that entity's reference and its residency, and
has a status (`active`, `frozen`, `closed`). A balance is
`(account, asset) -> amount`, and a transfer is `debit(from)`,
`credit(to)` at one height - the same shape as a bank ledger entry, not
a UTXO set. The chain is **multi-asset**: an account may hold any number
of registered stablecoins, and each one is a row in `node.assets`.

Why the account model: the daily par test needs "outstanding supply" per
asset as a single number at a height; admission and freeze need an
entity to act on; and jurisdictional reporting needs the holder's
residency attached to the account, which a UTXO output does not carry.

## 3. Consensus and finality

Consensus is **BFT over a runtime-configured validator set**: each
validator has a public key (ML-DSA-65) and a weight in
`node.validator_set`. A block at height `h` is **final** when a quorum
certificate exists: signatures from more than two thirds of the total
weight in distinct precommits for the same chain, environment, validator
epoch, height, round and block ID. The ID binds the parent, ordered
operations, protocol version, consensus time and resulting state root.
Safety assumes less than one third Byzantine weight; progress requires
eventual synchrony and a responsive quorum. A single validator tests
execution, not fault tolerance.

- **No reorg past finality.** A node that receives a conflicting block
  at a finalized height refuses it; the conflicting validator's
  evidence is recorded and it can be removed from the set by an
  authority operation.
- **Propose, prevote, precommit.** One proposer per height (determined
  from the validator set and round), one round at a time. A round
  timeout produces no state change - the operations are re-proposed,
  never half-committed.
- **Durable votes.** Use a reviewed Tendermint-style locking protocol.
   Persist vote intent and lock before signing; never unlock on timeout.
   A conflicting proposal requires a valid higher-round prevote quorum
   from before the proposal round. Conflicting votes in the same epoch,
   height, round and step are equivocation, not votes in distinct steps.
   Restore the signing journal before rejoining or abstain.
- **Membership.** Genesis pins the initial set. A governance change
   certified by the current set at height H applies at H+1. Reject
   mixed epochs and uncommitted configuration edits.
- **Safety over liveness.** If less than a quorum of weight is online
  the chain stops finalizing. That is the intended trade-off: a chain
  that finalizes must never be able to finalize two different states.

The validator set, weights, and the upgrade authority are **runtime
data**, never build inputs. The development fleet runs a single
validator; a production set is provisioned at enroll.

## 4. State and block model

A block contains, in order: `height`, `parent_hash`, the ordered
`operations`, the `state_root`, and the quorum `certificate`. The
`state_root` is a hash over the canonical encoding of the full account
set and all other execution state in [the execution contract](settlement-integrity.md)
after applying the block's operations. `node.state_roots` stores one
root per height - the replay oracle: applying the committed operations
from genesis reproduces every root, so divergence is detected at the
block that caused it, never silently forked.

The block store is append-only. History is never deleted or rewritten:
the regulator's records obligation and the audit trail both depend on
it, and a chain that could rewrite a finalized block would fail the
"the ledger cannot roll back after the daily snapshot" requirement.

## 5. Protocol operations

| Operation | Actor | Validation (all fail-closed) |
|---|---|---|
| `transfer` | holder (account key) | the asset is `active`; both accounts admitted; neither frozen; sender balance of that asset sufficient; amount > 0 |
| `reserve_snapshot` | registered reserve authority | increasing version, signed asset evidence and matched reconciliation per settlement integrity section 3; no supply change |
| `mint` | asset issuer authority | active asset, admitted unfrozen recipient, positive amount, current passing snapshot, sufficient unallocated backing and unused settled posting as defined in section 3 of the execution contract |
| `redeem` | holder | issuer receipt, sufficient balance, unique claim, positive amount, capped fee, committed limit if applicable; burn and reserve claim together |
| `admit` | issuer authority | legal entity + residency + KYC evidence reference present |
| `deny` | issuer authority | pending admission only |
| `freeze` / `unfreeze` | issuer authority | reason recorded; freeze blocks every transfer leg |
| `close` | issuer authority | every asset balance is zero |
| `register_asset` / `suspend_asset` / `retire_asset` | issuer authority + operator approval | asset row with code, reference currency, par value, fee cap, authority, reserve eligibility; status transition only |

Every operation names its `asset_id`; validation reads the asset row and
applies it. Supply changes only in `mint` and `redeem`. There is no
`admin_set_supply`, no `set_rate`, and no interest operation. A fee
above the asset's cap is an **invalid** operation, not a rejected request
the caller can retry with a different number - the cap is in the asset
row and validated against it at execution.

## 6. The key boundary

Validator signing keys, the issuer authority key, the reserve authority key
and account keys are **never** stored in any table, config, log, or artifact.
The node holds public keys and references; a signature is requested from the
platform signing boundary, `sentin8:keys` (`POST /v1/signatures`, keyed by a
registered key identity, producing one ML-DSA-65 signature over the exact
canonical bytes supplied and never returning key material). A deployment whose
signing boundary is unavailable refuses to sign rather than falling back to
software keys. The platform's secret-reference store is the reference plane; it
is not the signing oracle.

## 7. Confidentiality (open question)

A corporate balance and its counterparty set are commercially
sensitive. Full replication of all balances to every validator is the
default of most account-based chains and the reason Canton exists.
Three candidates, not yet chosen:

1. **Permissioned partition** - the validator set sees all state, but
   the state is encrypted at rest and the API exposes only the
   caller's own accounts to the caller and the aggregate to the issuer.
2. **Validator subset** - a corporate's accounts are only replicated to
   a subset of validators with a confidentiality agreement.
3. **Commitment model** - balances are commitments on-chain and the
   disclosure is off-chain, to the holder and the regulator on demand.

The regulatory text does not require a specific model; the data
security policy must cover the distributed ledger, and the record
retention obligation requires the data to be available for the
retention horizon. The decision belongs to the issuer and the validator
set, to be recorded in this section when taken.

## 8. Invariants

1. Supply changes only by the asset's authority-signed `mint` or a
   holder-signed `redeem`.
2. Same ordered operations, same state root.
3. No reorg past finality; history is append-only.
4. A fee above the asset's cap is invalid at validation.
5. An unadmitted or frozen account cannot transact.
6. No private key in any table, config, log, or artifact.
7. No EVM, no Solidity, no public base layer, no classical fallback.
8. Every operation names an `asset_id`; the state machine reads the
   asset row and never branches on a hardcoded asset code.

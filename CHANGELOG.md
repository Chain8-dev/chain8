# Changelog - chain8

## 1.0.0 - the Chain8 vertical: the multi-asset settlement chain

- **The chain8 vertical group** (`Chain8-dev`, domain `chain8.dev`): the
  Chain8 settlement chain, a multi-stablecoin settlement rail where any
  registered stablecoin is an asset row and any jurisdiction is a rule
  profile, not a release. Group docs (`README.md`, `DESIGN.md`, `BUSINESS.md`) and
  the design corpus under `design/` (`chain8-technical-design.md`,
  `stablecoin-regulatory-design.md`) are the design of record; the service
  repos land against them.

- **Named reserve classes and operator-provisioned registry rows.** An asset's
  eligible reserve classes are now rows in `reserve.classes` (asset, class id,
  code, label, eligibility) rather than a bare number per position: a pinned
  close derives its eligible set from those rows, a valuation refuses a class the
  asset has not registered, and the valuation form supplies a class per position
  (the `asset_class: 0` default that made every operator valuation report a
  breach is gone). The asset registry, the reserve classes and the regulatory
  registry (jurisdictions, regulators, rule profiles, return templates, filing
  obligations) are now provisioned through the operator surface: the node
  registry gained register and status-transition endpoints, each service gained
  an idempotent `POST /v1/admin/.../seed` applying its embedded deployment
  profile (`chain8-node/seed/profile.json`, `chain8-reserve/seed/profile.json`,
  `chain8-regulatory/seed/profile.json`), and `design/jurisdiction-ca.md` holds
  the Canadian profile (asset row `CAD8`, reserve classes, rule profile). The
  inbound `sentin8:sys:service:updated` env-init rows in the BUSINESS docs are
  corrected: no Bus consumer runs in these services.

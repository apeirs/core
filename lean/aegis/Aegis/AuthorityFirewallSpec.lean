import Aegis.V2DecisionSpec

namespace Aegis

/-- Typed multi-chain payload classification for Aegis Maxima Pillar 2 (`AuthorityFirewall`):
    separates height-bounded value transfers from standing-authority mutations that drove 2025-2026 exploits
    (Binance `0x05` EIP-7702 delegation, Bybit/Wasabi `delegatecall` upgrades, Drift unbounded `durable nonces`,
    and Gnosis Pay reverting `ERC-1271` staticcalls). -/
inductive PayloadClassification where
  | boundedValueTransfer (maxSpendHeight : Nat)
  | eip7702Delegation0x05
  | delegatecallStorageWrite
  | unboundedDurableNonce
  | revertingErc1271Staticcall
  | unknownExtension
  deriving Repr, DecidableEq

/-- Operational `Guard` firewall policy check requiring height-bounded transfer semantics,
    verified multi-client snapshot quorum (`minRequiredClients >= 2`, `Pillar 4`), and cross-chain
    supply conservation (`totalMinted <= lockedBacking`). -/
def evaluateAuthorityFirewall
    (currentHeight : Nat)
    (verifiedClientCount minRequiredClients : Nat)
    (totalMintedSupply lockedBackingSupply : Nat)
    (payload : PayloadClassification) : Verdict :=
  if decide (lockedBackingSupply < totalMintedSupply) then
    Verdict.reject
  else
    match payload with
    | PayloadClassification.eip7702Delegation0x05 => Verdict.reject
    | PayloadClassification.delegatecallStorageWrite => Verdict.reject
    | PayloadClassification.unboundedDurableNonce => Verdict.reject
    | PayloadClassification.revertingErc1271Staticcall => Verdict.reject
    | PayloadClassification.unknownExtension => Verdict.unknown
    | PayloadClassification.boundedValueTransfer maxHeight =>
      if decide (maxHeight < currentHeight) then
        Verdict.reject
      else if decide (verifiedClientCount < minRequiredClients) || decide (minRequiredClients < 2) then
        Verdict.unknown
      else
        Verdict.matchOk

/-- Locked Maxima Firewall Statement: `evaluateAuthorityFirewall` returns `MATCH` if and only if
    supply conservation holds (`totalMintedSupply <= lockedBackingSupply`), at least `minRequiredClients >= 2`
    independent clients verified the snapshot (`trial-manifest.json`), and the payload is a non-expired
    `boundedValueTransfer`. -/
def AuthorityFirewallSoundnessStmt : Prop :=
  ∀ (currentHeight verifiedClientCount minRequiredClients totalMinted lockedBacking : Nat)
    (payload : PayloadClassification),
    evaluateAuthorityFirewall currentHeight verifiedClientCount minRequiredClients totalMinted lockedBacking payload = Verdict.matchOk ↔
    (totalMinted ≤ lockedBacking ∧
     2 ≤ minRequiredClients ∧
     minRequiredClients ≤ verifiedClientCount ∧
     ∃ maxHeight, payload = PayloadClassification.boundedValueTransfer maxHeight ∧ currentHeight ≤ maxHeight)

end Aegis

/-
Record-shaped tail scan decision for the generated word binding.
-/
import ParserProofs.TailScan

namespace ParserProofs.Runtime.TailScan

open ParserProofs

structure Input where
  mode : UInt64
  tokenBits : UInt64
  nextTokenBits : UInt64
  stateBits : UInt64
  oracleBits : UInt64

structure Result where
  encoded : UInt64

-- @describe word
def run (input : Input) : Result :=
  let decoded := ptsDecodeInput input.tokenBits.toNat input.nextTokenBits.toNat input.stateBits.toNat input.oracleBits.toNat
  ⟨UInt64.ofNat (ptsEncodeAction (ptsDecision input.mode.toNat decoded))⟩

end ParserProofs.Runtime.TailScan

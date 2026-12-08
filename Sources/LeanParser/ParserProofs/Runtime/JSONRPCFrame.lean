/-
Record-shaped JSON-RPC frame plan for the generated scan binding.
Action codes: 0 needMoreHeader, 1 terminate, 2 dropHeader, 3 discardFrame,
4 needBody, 5 consumeFrame.
-/
import ParserProofs.JSONRPCFrame

namespace ParserProofs.Runtime.JSONRPCFrame

open ParserProofs.JSONRPCFrame

structure Input where
  bytes : ByteArray
  maxBody : UInt64
  maxHeader : UInt64

structure Result where
  action : UInt64
  first : UInt64
  second : UInt64
  third : UInt64

private def actionCode : FrameAction → Nat
  | .needMoreHeader => 0
  | .terminate => 1
  | .dropHeader => 2
  | .discardFrame => 3
  | .needBody => 4
  | .consumeFrame => 5

/-- Interpret the UInt64 bits as a two's-complement signed value so negative
Swift-side sentinel limits round-trip through the generated word ABI. -/
private def signedOfBits (u : UInt64) : Int :=
  let n := u.toNat
  if n ≥ 9223372036854775808 then Int.ofNat (n - 9223372036854775808) - 9223372036854775808
  else Int.ofNat n

-- @describe word
def run (input : Input) : Result :=
  let plan := framePlan (ByteInput.ofArray input.bytes) (signedOfBits input.maxBody) (signedOfBits input.maxHeader)
  ⟨UInt64.ofNat (actionCode plan.action), UInt64.ofNat plan.first, UInt64.ofNat plan.second, UInt64.ofNat plan.third⟩

end ParserProofs.Runtime.JSONRPCFrame

import ParserProofs.RangeMemberToRuntime

namespace ParserProofs.Runtime.RangeMemberFallback

open ParserProofs.RangeMemberFallback

structure ScanInput where
  member : ByteArray
  receiver : UInt8
  arity : UInt64

structure ScanResult where
  typedFallback : Bool
  sourceLookup : Bool
  resultFallback : Bool

private def decodeReceiver : UInt8 → Receiver
  | 1 => .intRange
  | 2 => .longRange
  | 3 => .charRange
  | 4 => .uintRange
  | 5 => .ulongRange
  | 6 => .intProgression
  | 7 => .longProgression
  | 8 => .charProgression
  | 9 => .uintProgression
  | 10 => .ulongProgression
  | _ => .other

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let decision := eligibility (decodeReceiver input.receiver)
    ((String.fromUTF8? input.member).getD "") input.arity.toNat
  ⟨decision.typedFallback, decision.sourceLookup, decision.resultFallback⟩

end ParserProofs.Runtime.RangeMemberFallback

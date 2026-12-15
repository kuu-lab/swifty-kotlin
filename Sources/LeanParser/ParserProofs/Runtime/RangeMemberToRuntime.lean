import ParserProofs.RangeMemberToRuntime

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe word ParserProofs.Runtime.RangeMemberFallback.run
def run (input : ScanInput) : ScanResult :=
  let decision := eligibility (decodeReceiver input.receiver)
    ((String.fromUTF8? input.member).getD "") input.arity.toNat
  ⟨decision.typedFallback, decision.sourceLookup, decision.resultFallback⟩

end ParserProofs.Runtime.RangeMemberFallback
end

section
namespace ParserProofs.Runtime.RangeRuntimeDispatch

open ParserProofs.RangeRuntimeDispatch

structure ScanInput where
  member : ByteArray
  receiver : Receiver
  arityBits : UInt64

structure ScanResult where
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.RangeRuntimeDispatch.run
def run (input : ScanInput) : ScanResult :=
  let name := (String.fromUTF8? input.member).bind fun member =>
    linkName input.receiver member input.arityBits.toInt64.toInt
  ⟨(name.getD "").toUTF8.data.map (·.toUInt64)⟩

end ParserProofs.Runtime.RangeRuntimeDispatch
end

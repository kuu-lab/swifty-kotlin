import ParserProofs.RangeRuntimeDispatch

namespace ParserProofs.Runtime.RangeRuntimeDispatch

open ParserProofs.RangeRuntimeDispatch

structure ScanInput where
  member : ByteArray
  receiver : UInt64
  arityBits : UInt64

structure ScanResult where
  bytes : Array UInt64

private def decodeReceiver : Nat → Receiver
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
  let name := (String.fromUTF8? input.member).bind fun member =>
    linkName (decodeReceiver input.receiver.toNat) member input.arityBits.toInt64.toInt
  ⟨(name.getD "").toUTF8.data.map (·.toUInt64)⟩

end ParserProofs.Runtime.RangeRuntimeDispatch

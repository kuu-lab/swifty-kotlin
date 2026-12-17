import ParserProofs.RangeMemberToRuntime

namespace ParserProofs.Runtime.RangeRuntimeDispatch

open ParserProofs.RangeRuntimeDispatch

structure ScanInput where
  member : ByteArray
  receiver : Receiver
  arityBits : UInt64

structure ScanResult where
  bytes : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let name := (String.fromUTF8? input.member).bind fun member =>
    linkName input.receiver member input.arityBits.toInt64.toInt
  ⟨(name.getD "").toUTF8.data.map (·.toUInt64)⟩

end ParserProofs.Runtime.RangeRuntimeDispatch

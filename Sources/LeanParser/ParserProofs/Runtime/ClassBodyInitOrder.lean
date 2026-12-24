import ParserProofs.ClassInitializationAndFlowPlans

namespace ParserProofs.Runtime.ClassBodyInitOrder

open ParserProofs.ClassBodyInitOrder

structure ScanInput where
  kinds : ByteArray
  constructorPropertyCount : UInt64

structure ScanResult where
  words : Array UInt64

private def decodeKind : UInt8 → MemberKind
  | 1 => .property
  | 2 => .initBlock
  | _ => .ignored

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let entries := plan (input.kinds.toList.map decodeKind) input.constructorPropertyCount.toNat
  ⟨entries.foldl (fun words entry => match entry with
    | .property index => (words.push 1).push index.toUInt64
    | .initBlock index => (words.push 2).push index.toUInt64) #[]⟩

end ParserProofs.Runtime.ClassBodyInitOrder

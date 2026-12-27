import ParserProofs.StatementAndDeclarationShapePlans

set_option warningAsError true

section

/- Original module: StatementKind. -/

/-
Record-shaped statement kind classification for the generated scan binding.
-/

namespace ParserProofs.Runtime.StatementKind

open ParserProofs

structure Input where
  children : Array UInt64
  leadClass : UInt64

structure Result where
  encoded : UInt64

-- @describe word ParserProofs.Runtime.StatementKind.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (skEncode (skClassify input.leadClass.toNat (input.children.toList.map UInt64.toNat)))⟩

end ParserProofs.Runtime.StatementKind

end

section

/- Original module: StatementRanges. -/

/-
Record-shaped statement ranges scan for the generated scan binding.
Ranges are flattened into the trailing array as (start, end) pairs.
-/

namespace ParserProofs.Runtime.StatementRanges

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  ranges : Array UInt64

-- @describe word ParserProofs.Runtime.StatementRanges.run
def run (input : Input) : Result :=
  let ranges := srScan (input.tokens.toList.map UInt64.toNat)
  ⟨ranges.foldl (fun acc (s, e) => acc.push (UInt64.ofNat s) |>.push (UInt64.ofNat e)) #[]⟩

end ParserProofs.Runtime.StatementRanges

end

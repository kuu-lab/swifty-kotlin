/-
Record-shaped named type scan for the generated word binding.
Input is the flattened (class, width) token pairs; an odd word count is
invalid and yields success = 0 with zeroed fields.
-/
import ParserProofs.TypeReferenceSyntax

namespace ParserProofs.Runtime.NamedTypeScan

open ParserProofs

structure Input where
  pairs : Array UInt64

structure Result where
  success : UInt8
  consumed : UInt64
  nullable : UInt8
  segments : UInt64

private def pairAt (pairs : Array UInt64) (index : Nat) : Nat × Nat :=
  let c := (pairs[2 * index]?).getD 0
  let w := (pairs[2 * index + 1]?).getD 0
  (c.toNat, w.toNat)

-- @describe word
def run (input : Input) : Result :=
  if input.pairs.size % 2 != 0 then ⟨0, 0, 0, 0⟩ else
  let count := input.pairs.size / 2
  let tokens := (List.range count).map fun i => pairAt input.pairs i
  let outcome := ntScan tokens
  ⟨(if outcome.success then 1 else 0),
   UInt64.ofNat outcome.consumed,
   (if outcome.nullable then 1 else 0),
   UInt64.ofNat outcome.segments⟩

end ParserProofs.Runtime.NamedTypeScan

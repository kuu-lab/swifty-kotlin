/-
Record-shaped spill slot layout for the generated word binding.
Input: count, then per-expression opaque id. Output: valid flag, then one slot
index per expression in input order.
-/
import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.SpillSlotLayout

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  slots : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let exprs := (List.range count).map fun index => wordAt words (1 + index)
  let slots := assignSlots exprs
  ⟨if valid then 1 else 0, slots.map (fun pair => pair.2.toUInt64) |>.toArray⟩

end ParserProofs.Runtime.SpillSlotLayout

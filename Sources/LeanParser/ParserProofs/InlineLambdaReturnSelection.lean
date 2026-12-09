import Init.Data.Array.Find

namespace ParserProofs.InlineLambdaReturnSelection

def select (symbols : Array UInt64) (invoked : Option UInt64) : Option Nat :=
  match invoked with
  | some symbol => symbols.findIdx? (· == symbol)
  | none => if symbols.size == 1 then some 0 else none

theorem explicit_selects_first_match {symbols : Array UInt64} {symbol : UInt64} {index : Nat} :
    select symbols (some symbol) = some index ↔
      ∃ h : index < symbols.size,
        symbols[index] = symbol ∧
          ∀ earlier (hlt : earlier < index), symbols[earlier]'(Nat.lt_trans hlt h) ≠ symbol := by
  simpa [select] using
    (Array.findIdx?_eq_some_iff_getElem (xs := symbols) (p := (· == symbol)) (i := index))

theorem explicit_miss_has_no_fallback {symbols : Array UInt64} {symbol : UInt64} :
    select symbols (some symbol) = none ↔ ∀ candidate ∈ symbols, candidate ≠ symbol := by
  simp [select]

theorem missing_symbol_selects_only_singleton {symbols : Array UInt64} {index : Nat} :
    select symbols none = some index ↔ symbols.size = 1 ∧ index = 0 := by
  by_cases h : symbols.size = 1
  · simp [select, h, eq_comm]
  · simp [select, h]

end ParserProofs.InlineLambdaReturnSelection

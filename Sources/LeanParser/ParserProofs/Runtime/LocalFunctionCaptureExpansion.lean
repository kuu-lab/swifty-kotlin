import Std.Data.HashMap.Basic
import Std.Data.HashSet.Basic

namespace ParserProofs.Runtime.LocalFunctionCaptureExpansion

structure Input where
  values : Array UInt64

structure Result where
  valid : Bool
  captures : Array UInt64

private structure Binding where
  symbol : UInt64
  delegate : Bool

private def preferredBinding (candidate current : Binding) : Binding :=
  if candidate.delegate != current.delegate then
    if candidate.delegate then candidate else current
  else if (candidate.symbol ^^^ 0x80000000) > (current.symbol ^^^ 0x80000000) then
    candidate
  else
    current

private theorem delegateBeatsLocal (delegate localSymbol : UInt64) :
    preferredBinding ⟨delegate, true⟩ ⟨localSymbol, false⟩ = ⟨delegate, true⟩ ∧
    preferredBinding ⟨localSymbol, false⟩ ⟨delegate, true⟩ = ⟨delegate, true⟩ := by
  simp [preferredBinding]

private def dependency (binding : Option Binding) (fallback : UInt64) : Option UInt64 :=
  match binding with
  | some bound => some bound.symbol
  | none => if fallback == 0xffffffffffffffff then none else some fallback

private theorem bindingBeatsFallback (binding : Binding) (fallback : UInt64) :
    dependency (some binding) fallback = some binding.symbol := rfl

private abbrev Bindings := Std.HashMap UInt64 Binding
private abbrev Arguments := Std.HashMap UInt64 (Array (UInt64 × UInt64))

private def expand (roots : Array UInt64) (bindings : Bindings) (arguments : Arguments)
    (argumentCount : Nat) : Array UInt64 := Id.run do
  let mut captures := roots
  let mut seen : Std.HashSet UInt64 := {}
  for root in roots do
    seen := seen.insert root
  for index in [:roots.size + argumentCount] do
    if index >= captures.size then break
    if let some args := arguments[captures[index]!]? then
      for (value, fallback) in args do
        if let some symbol := dependency bindings[value]? fallback then
          if !seen.contains symbol then
            seen := seen.insert symbol
            captures := captures.push symbol
  return captures

/- Three section lengths, the root symbols, then (symbol, value) pairs for
   locals and delegates. Each remaining row is a function symbol, argument
   count, and (value, symbol-ref or UInt64.max) pairs in callable argument
   order. IDs carry the low 32 bits of the original signed IDs. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  let words := input.values
  if words.size < 3 then return ⟨false, #[]⟩
  let rootCount := words[0]!.toNat
  let localCount := words[1]!.toNat
  let bindingCount := localCount + words[2]!.toNat
  let bindingStart := 3 + rootCount
  let argumentStart := bindingStart + 2 * bindingCount
  if argumentStart > words.size then return ⟨false, #[]⟩
  let roots := words.extract 3 bindingStart
  let mut bindings : Bindings := {}
  for index in [:bindingCount] do
    let offset := bindingStart + 2 * index
    let candidate : Binding := ⟨words[offset]!, decide (index >= localCount)⟩
    let value := words[offset + 1]!
    let winner := (bindings[value]?).elim candidate (preferredBinding candidate)
    bindings := bindings.insert value winner

  let mut arguments : Arguments := {}
  let mut cursor := argumentStart
  let mut argumentCount := 0
  for _ in [:words.size - argumentStart] do
    if cursor == words.size then break
    if cursor + 2 > words.size then return ⟨false, #[]⟩
    let symbol := words[cursor]!
    let count := words[cursor + 1]!.toNat
    cursor := cursor + 2
    if count > (words.size - cursor) / 2 then return ⟨false, #[]⟩
    let mut row := #[]
    for _ in [:count] do
      row := row.push (words[cursor]!, words[cursor + 1]!)
      cursor := cursor + 2
    arguments := arguments.insert symbol row
    argumentCount := argumentCount + count

  return ⟨true, expand roots bindings arguments argumentCount⟩

end ParserProofs.Runtime.LocalFunctionCaptureExpansion

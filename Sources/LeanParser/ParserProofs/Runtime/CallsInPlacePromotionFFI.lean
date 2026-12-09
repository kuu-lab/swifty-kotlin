import ParserProofs.CallsInPlacePromotion

namespace ParserProofs.Runtime.CallsInPlacePromotionFFI

open ParserProofs.CallsInPlacePromotion

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

private def word : Reader UInt64 := do
  let words ← read
  let index ← get
  let value ← words[index]?
  set (index + 1)
  return value

private def counted (element : Reader α) : Reader (List α) := do
  let count := (← word).toNat
  let remaining := (← read).size - (← get)
  guard (count ≤ remaining)
  let mut reversed := []
  for _ in [:count] do
    reversed := (← element) :: reversed
  return reversed.reverse

-- Safe-call bit, parameter symbols, (argument index, parameter index) pairs,
-- (parameter symbol, invocation kind) pairs, and a capture list per argument.
-- Each list has a leading count. Output words are the distinct candidate symbols.
private def readCall : Reader Call := do
  let safe ← word
  guard (safe ≤ 1)
  let parameters ← counted word
  let bindings ← counted do
    return ⟨(← word).toNat, (← word).toNat⟩
  let effects ← counted do
    let symbol ← word
    let kind ← match ← word with
      | 0 => pure InvocationKind.unknown
      | 1 => pure InvocationKind.atMostOnce
      | 2 => pure InvocationKind.atLeastOnce
      | 3 => pure InvocationKind.exactlyOnce
      | _ => failure
    return ⟨symbol, kind⟩
  let initialized ← counted (counted word)
  return ⟨safe == 1, parameters, bindings, effects, initialized.toArray⟩

@[export kswiftk_lean_calls_in_place_promotion_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words := (List.range inputCount.toNat).toArray.map fun index =>
    readInput context index.toUInt64
  let failureResult : UInt64 := 0xffffffffffffffff
  let some (call, consumed) := (readCall.run words).run 0 | return failureResult
  if consumed != words.size then return failureResult
  let result := candidates call
  for (symbol, index) in result.zipIdx do
    writeOutput context index.toUInt64 symbol
  return result.length.toUInt64

end ParserProofs.Runtime.CallsInPlacePromotionFFI

import Std.Data.HashSet

namespace ParserProofs.InlineTypeSubstitution

inductive Shape where
  | other
  | variable (index : Nat)
  | nominal (symbol : UInt64) (arguments : List (Option Nat))
  | function (receiver : Option Nat) (parameters : List Nat) (result : Nat)
  | kClass (argument : Nat)
  | normalizedActual (shape : Nat)

private def projectedPairs (expected actual : List (Option Nat)) : List (Nat × Nat) :=
  (expected.zip actual).filterMap fun (lhs, rhs) => do
    return (← lhs, ← rhs)

private def functionPairs (expectedReceiver actualReceiver : Option Nat)
    (expectedParams actualParams : List Nat) (expectedResult actualResult : Nat) :
    List (Nat × Nat) :=
  projectedPairs [expectedReceiver] [actualReceiver] ++
    expectedParams.zip actualParams ++ [(expectedResult, actualResult)]

private def firstBinding (existing : Option Nat) (actual : Nat) : Option Nat :=
  existing.or (some actual)

def collect (shapes : Array Shape) (roots : List (Nat × Nat))
    (variableCount : Nat) : Array (Option Nat) := Id.run do
  let mut bindings := Array.replicate variableCount none
  let mut pending := roots
  let mut visited : Std.HashSet (Nat × Nat) := {}
  while !pending.isEmpty do
    let pair :: rest := pending | break
    pending := rest
    if visited.contains pair then continue
    visited := visited.insert pair
    let (expected, actual) := pair
    if let .variable slot := shapes.getD expected .other then
      bindings := bindings.set! slot (firstBinding (bindings[slot]?.join) actual)
      continue
    let actualShape := match shapes.getD actual .other with
      | .normalizedActual shape => shapes.getD shape .other
      | shape => shape
    let children := match shapes.getD expected .other, actualShape with
      | .nominal expectedSymbol expectedArgs, .nominal actualSymbol actualArgs =>
        if expectedSymbol == actualSymbol then projectedPairs expectedArgs actualArgs else []
      | .function expectedReceiver expectedParams expectedResult,
        .function actualReceiver actualParams actualResult =>
        functionPairs expectedReceiver actualReceiver expectedParams actualParams expectedResult actualResult
      | .kClass expectedArgument, .kClass actualArgument => [(expectedArgument, actualArgument)]
      | _, _ => []
    pending := children ++ pending
  return bindings

theorem first_binding_wins (first later : Nat) :
    firstBinding (some first) later = some first := rfl

theorem star_skips_its_position (expected actual : List (Option Nat)) (argument : Option Nat) :
    projectedPairs (none :: expected) (argument :: actual) = projectedPairs expected actual := rfl

theorem receiver_precedes_parameters_and_result
    (expectedReceiver actualReceiver : Nat) (expectedParams actualParams : List Nat)
    (expectedResult actualResult : Nat) :
    functionPairs (some expectedReceiver) (some actualReceiver)
      expectedParams actualParams expectedResult actualResult =
      (expectedReceiver, actualReceiver) :: (expectedParams.zip actualParams ++ [(expectedResult, actualResult)]) := rfl

end ParserProofs.InlineTypeSubstitution

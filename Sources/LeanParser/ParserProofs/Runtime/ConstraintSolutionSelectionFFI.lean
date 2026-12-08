import ParserProofs.ConstraintSolutionSelection

set_option warningAsError true

namespace ParserProofs.Runtime.ConstraintSolutionSelectionFFI

open ParserProofs.ConstraintSolutionSelection

@[extern "kswiftk_lean_constraint_solution_read"]
opaque readInput (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_constraint_solution_lower"]
opaque lowerCandidate (context : USize) (row : USize) : TypeKey

@[extern "kswiftk_lean_constraint_solution_upper"]
opaque upperCandidate (context : USize) (row : USize) : TypeKey

@[extern "kswiftk_lean_constraint_solution_is_subtype"]
opaque isSubtype (context : USize) (lower upper : TypeKey) : Bool

@[extern "kswiftk_lean_constraint_solution_emit"]
opaque emitDecision (context : USize) (kind : UInt8) (row : USize)
    (candidate other : TypeKey) : IO Unit

private def decodeFlag (word : UInt64) : Option Bool :=
  if word == 0 then some false else if word == 1 then some true else none

private def readRow (context : USize) (row : Nat) : Option Row := Id.run do
  let offset := USize.ofNat row * 4
  let hasExplicit := decodeFlag (readInput context offset)
  let explicitType := (readInput context (offset + 1)).toUInt32
  let hasLower := decodeFlag (readInput context (offset + 2))
  let hasUpper := decodeFlag (readInput context (offset + 3))
  match hasExplicit, hasLower, hasUpper with
  | some hasExplicit, some hasLower, some hasUpper =>
    return some {
      explicit := if hasExplicit then some explicitType else none
      hasLower := hasLower
      hasUpper := hasUpper
    }
  | _, _, _ => return none

private def emitStep (context : USize) (step : Step) : IO Unit := do
  let row := USize.ofNat step.row
  match step.decision with
  | .selected candidate => emitDecision context 0 row candidate 0
  | .conflictingBounds lower upper => emitDecision context 1 row lower upper
  | .candidateError candidate => emitDecision context 2 row candidate 0

@[export kswiftk_lean_constraint_solution_compute]
def compute (context rowCount : USize) (errorType : TypeKey) : IO Bool := do
  let mut rows : Array Row := #[]
  for row in [:rowCount.toNat] do
    match readRow context row with
    | some value => rows := rows.push value
    | none => return false

  let steps := selectRows errorType rows.toList
    (fun row => lowerCandidate context (USize.ofNat row))
    (fun row => upperCandidate context (USize.ofNat row))
    (isSubtype context)
  for step in steps do
    emitStep context step
  return true

end ParserProofs.Runtime.ConstraintSolutionSelectionFFI

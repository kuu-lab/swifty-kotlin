import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

inductive SupertypeConstructorTail where
  | typeOnly
  | call (close : Nat)
  deriving DecidableEq

def onlySemicolonsRemain (input : Input) (index : Nat) : Nat → Bool
  | 0 => true
  | fuel + 1 =>
    (input.get index).kind == .semicolon && onlySemicolonsRemain input (index + 1) fuel

def scanSupertypeConstructorTail (input : Input) (typeEnd : Nat) : Option SupertypeConstructorTail :=
  if typeEnd == input.count then some .typeOnly
  else if (input.get typeEnd).kind != .openParen then none
  else
    let after := offsetPastParens input typeEnd (some (input.count - typeEnd))
    if typeEnd + 1 < after && after ≤ input.count &&
      onlySemicolonsRemain input after (input.count - after) then
      some (.call (after - 1))
    else none

theorem completeSupertypeHasNoConstructorTail (complete : typeEnd = input.count) :
    scanSupertypeConstructorTail input typeEnd = some .typeOnly := by
  simp [scanSupertypeConstructorTail, complete]

theorem supertypeConstructorCallIff :
    let after := offsetPastParens input typeEnd (some (input.count - typeEnd))
    scanSupertypeConstructorTail input typeEnd = some (.call close) ↔
      typeEnd ≠ input.count ∧ (input.get typeEnd).kind = .openParen ∧
      typeEnd + 1 < after ∧ after ≤ input.count ∧
      onlySemicolonsRemain input after (input.count - after) = true ∧ close = after - 1 := by
  dsimp only
  by_cases complete : typeEnd = input.count
  · simp [scanSupertypeConstructorTail, complete]
  by_cases opening : (input.get typeEnd).kind = .openParen
  · simp only [scanSupertypeConstructorTail, complete, beq_iff_eq, ↓reduceIte,
      opening, bne_self_eq_false, Bool.false_eq_true, true_and]
    split <;> simp_all [Bool.and_eq_true, and_assoc]
    exact eq_comm
  · simp [scanSupertypeConstructorTail, complete, opening]

theorem supertypeConstructorCannotStartInsideType
    (call : scanSupertypeConstructorTail input typeEnd = some (.call close))
    (inside : index < typeEnd) :
    index ≠ typeEnd ∧ index < close := by
  have bounds := (supertypeConstructorCallIff (input := input) |>.mp call).2.2.1
  have closeEq := (supertypeConstructorCallIff (input := input) |>.mp call).2.2.2.2.2
  constructor <;> omega

/-- Scan the tail of a supertype entry starting at `start`: 0 = no valid tail,
1 = type-only (nothing after the type), `close + 2` = constructor call whose
closing parenthesis is at input index `close`. -/
-- @describe borrowedTokenScan TypeArguments.FFI.scanSupertypeConstructorTailFFI
@[export kswiftk_lean_supertype_constructor_tail]
def scanSupertypeConstructorTailFFI (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure <| match scanSupertypeConstructorTail input start.toNat with
  | none => 0
  | some .typeOnly => 1
  | some (.call close) => close.toUInt64 + 2

end TypeArguments.FFI

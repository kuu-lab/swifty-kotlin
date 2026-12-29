import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

structure ConstructorArgumentState where
  angles : Nat := 0
  groups : GroupDepth := {}
  objectHeader : Bool := false

def ConstructorArgumentState.atTopLevel (state : ConstructorArgumentState) : Bool :=
  state.angles == 0 && state.groups.paren == 0 && state.groups.bracket == 0 && state.groups.brace == 0

def splitsConstructorArgument (state : ConstructorArgumentState) (kind : Kind) : Bool :=
  kind == .comma && state.atTopLevel && !state.objectHeader

def ConstructorArgumentState.advance (state : ConstructorArgumentState) (kind : Kind) : ConstructorArgumentState :=
  let objectHeader :=
    if state.atTopLevel && kind == .objectKeyword then true
    else state.objectHeader && !(state.atTopLevel && kind == .openBrace)
  let angles := match kind with
    | .openAngle => state.angles + 1
    | .closeAngle => state.angles - 1
    | _ => state.angles
  ⟨angles, state.groups.step kind, objectHeader⟩

def constructorArgumentEnd (input : Input) (index : Nat) (state : ConstructorArgumentState) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if splitsConstructorArgument state kind then index
    else constructorArgumentEnd input (index + 1) (state.advance kind) fuel

theorem constructorArgumentSplitIff :
    splitsConstructorArgument state kind = true ↔
      kind = .comma ∧ state.atTopLevel = true ∧ state.objectHeader = false := by
  simp [splitsConstructorArgument, and_assoc]

theorem constructorArgumentKeepsObjectHeaderComma (state : ConstructorArgumentState)
    (header : state.objectHeader = true) :
    splitsConstructorArgument state .comma = false := by
  simp [splitsConstructorArgument, header]

theorem constructorObjectHeaderChangesOnlyAtTopLevel (state : ConstructorArgumentState)
    (top : state.atTopLevel = true) :
    (state.advance .objectKeyword).objectHeader = true ∧
    (state.advance .openBrace).objectHeader = false := by
  simp [ConstructorArgumentState.advance, top]

theorem constructorArgumentScansPastParenOrObjectHeaderComma (state : ConstructorArgumentState)
    (comma : (input.get index).kind = .comma)
    (nested : state.groups.paren ≠ 0 ∨ state.objectHeader = true) :
    constructorArgumentEnd input index state (fuel + 1) =
      constructorArgumentEnd input (index + 1) (state.advance .comma) fuel := by
  rcases nested with paren | header
  · simp [constructorArgumentEnd, comma, splitsConstructorArgument, ConstructorArgumentState.atTopLevel, paren]
  · simp [constructorArgumentEnd, comma, splitsConstructorArgument, header]

theorem constructorArgumentEndInBounds :
    index ≤ constructorArgumentEnd input index state fuel ∧
    constructorArgumentEnd input index state fuel ≤ index + fuel := by
  induction fuel generalizing index state with
  | zero => simp [constructorArgumentEnd]
  | succ fuel ih =>
    rw [constructorArgumentEnd]
    split
    · omega
    · obtain ⟨lower, upper⟩ := ih (index := index + 1) (state := state.advance (input.get index).kind)
      omega

theorem constructorArgumentStopsAtSeparator
    (separator : splitsConstructorArgument state (input.get index).kind = true) :
    constructorArgumentEnd input index state (fuel + 1) = index := by
  simp [constructorArgumentEnd, separator]

/-- End of the constructor argument starting at `start`, scanning with empty
state; spans are meant to be chained past each top-level comma. Encoded as
`end + 1` so zero means failure. -/
-- @describe borrowedTokenScan TypeArguments.FFI.constructorArgumentEndFFI
@[export kswiftk_lean_supertype_constructor_argument_end]
def constructorArgumentEndFFI (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure ((constructorArgumentEnd input start.toNat {} (input.count - start.toNat)).toUInt64 + 1)

end TypeArguments.FFI

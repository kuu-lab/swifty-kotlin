import ParserProofs.AnonymousFunctionStart
import ParserProofs.Runtime.FrontendOperatorsRuntime

/-!
FFI wrapper for anonymous-function literal start lookahead.
Input: `[count, word(0), ..., word(count-1)]`. Output: 1 when accepted, 0 otherwise.
-/
namespace ParserProofs.Runtime.AnonymousFunctionStartFFI

open ParserProofs

@[extern "kswiftk_lean_anonymous_function_start_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_anonymous_function_start_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_anonymous_function_start_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  writeWord context (if afStartsAnonymousFunction words.reverse then 1 else 0)
  return 1

open TypeArguments.FFI in
def contextFunctionKeywordOffset (input : Input) (offset : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match (input.get offset).kind with
    | .modifier => contextFunctionKeywordOffset input (offset + 1) fuel
    | .funKeyword => some offset
    | _ => none

open TypeArguments.FFI in
def contextParameterFunctionOffset (input : Input) : Option Nat := do
  if (input.get 0).kind != .context then none else
    match scanBalancedDelimiter input 1 .openParen .closeParen with
    | .matched close =>
      let next := close + 1
      contextFunctionKeywordOffset input next (input.count - next)
    | .missingOpen _ | .exhausted _ => none

open TypeArguments.FFI in
theorem contextParameterFunctionRejectsUnclosedClause
    (unclosed : scanBalancedDelimiter input 1 .openParen .closeParen = .exhausted endIndex) :
    contextParameterFunctionOffset input = none := by
  simp [contextParameterFunctionOffset, unclosed]

open TypeArguments.FFI in
theorem contextFunctionKeywordOffsetFindsFun
    (accepted : contextFunctionKeywordOffset input offset fuel = some candidate) :
    (input.get candidate).kind = .funKeyword ∧ offset ≤ candidate ∧ candidate < offset + fuel := by
  induction fuel generalizing offset with
  | zero => simp [contextFunctionKeywordOffset] at accepted
  | succ fuel ih =>
    cases kind : (input.get offset).kind <;> simp [contextFunctionKeywordOffset, kind] at accepted
    · have facts := ih accepted
      exact ⟨facts.1, by omega, by omega⟩
    · subst candidate
      simp [kind]

@[export kswiftk_lean_context_parameter_function_offset]
def contextParameterFunctionOffsetFrom (context count : USize) : IO UInt64 :=
  return ((contextParameterFunctionOffset (TypeArguments.FFI.callbackInput context count)).getD 0).toUInt64

end ParserProofs.Runtime.AnonymousFunctionStartFFI

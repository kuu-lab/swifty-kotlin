import ParserProofs.Runtime.FrontendOperatorsRuntime

namespace ParserProofs.Runtime.SecondaryConstructorDelegation

open TypeArguments.FFI

inductive DelegationKind where
  | this | super
  deriving DecidableEq

structure Scan where
  kind : DelegationKind
  keywordIndex : Nat
  arguments : Option (Nat × Nat)
  deriving DecidableEq

def afterParens (input : Input) (start : Nat) : Nat :=
  match scanBalancedDelimiter input start .openParen .closeParen with
  | .matched index => index + 1
  | .exhausted index | .missingOpen index => index

def scanArguments (input : Input) (start : Nat) : Option (Nat × Nat) :=
  if start < input.count && (input.get start).kind == .openParen then
    some (start + 1, afterParens input start)
  else none

def scan (input : Input) (parameterOpen : Nat) : Option Scan := do
  let afterParameters := afterParens input parameterOpen
  let keywordIndex := if (input.get afterParameters).kind == .colon then
    afterParameters + 1 else afterParameters
  if keywordIndex >= input.count then none else
    let kind ← match (input.get keywordIndex).kind with
      | .thisKeyword => some .this
      | .superKeyword => some .super
      | _ => none
    return ⟨kind, keywordIndex, scanArguments input (keywordIndex + 1)⟩

theorem scanRejectsExhaustedParameters
    (exhausted : afterParens input parameterOpen = input.count) :
    scan input parameterOpen = none := by
  simp only [scan, exhausted]
  split <;> simp

theorem scanSelectsAfterColon
    (colon : (input.get (afterParens input parameterOpen)).kind = .colon)
    (present : afterParens input parameterOpen + 1 < input.count)
    (keyword : (input.get (afterParens input parameterOpen + 1)).kind = .superKeyword) :
    scan input parameterOpen =
      some ⟨.super, afterParens input parameterOpen + 1,
        scanArguments input (afterParens input parameterOpen + 1 + 1)⟩ := by
  simp [scan, colon, Nat.not_le.mpr present, keyword]

theorem scanArgumentsIncludesClosingToken
    (present : start < input.count) (opening : (input.get start).kind = .openParen)
    (matched : scanBalancedDelimiter input start .openParen .closeParen = .matched closing) :
    scanArguments input start = some (start + 1, closing + 1) := by
  simp [scanArguments, present, opening, afterParens, matched]

theorem scanArgumentsUsesExhaustedEnd
    (present : start < input.count) (opening : (input.get start).kind = .openParen)
    (exhausted : scanBalancedDelimiter input start .openParen .closeParen = .exhausted endIndex) :
    scanArguments input start = some (start + 1, endIndex) := by
  simp [scanArguments, present, opening, afterParens, exhausted]

@[extern "kswiftk_lean_emit_secondary_constructor_delegation"]
opaque emitScan (context keywordIndex argumentsStart argumentsEnd : USize) : IO Unit

@[export kswiftk_lean_secondary_constructor_delegation]
def scanFrom (context count start : USize) : IO UInt64 := do
  let some result := scan (callbackInput context count) start.toNat | return 0
  let (argumentsStart, argumentsEnd) := result.arguments.getD (0, 0)
  emitScan context result.keywordIndex.toUSize argumentsStart.toUSize argumentsEnd.toUSize
  return match result.kind with
    | .this => 1
    | .super => 2

end ParserProofs.Runtime.SecondaryConstructorDelegation

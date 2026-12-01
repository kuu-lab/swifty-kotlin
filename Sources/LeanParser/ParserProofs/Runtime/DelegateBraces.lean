import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

structure DelegateBraceState where
  sawBy : Bool := false
  objectPendingBody : Bool := false
  closedControlParen : Bool := false

inductive DelegateParenEdit where
  | unchanged | pop | push (followsControl : Bool)

def opensControlCondition : Kind → Bool
  | .whenKeyword | .ifKeyword | .catchKeyword | .forKeyword | .whileKeyword => true
  | _ => false

def continuesDelegateBrace (state : DelegateBraceState) (previous : Kind) : Bool :=
  state.sawBy && (state.objectPendingBody || (match previous with
    | .byKeyword | .whenKeyword | .ifKeyword | .elseKeyword | .tryKeyword
    | .finallyKeyword | .doKeyword | .objectKeyword => true
    | .closeParen => state.closedControlParen
    | _ => false))

def endsDelegateSupertypeEntry (state : DelegateBraceState) : Bool :=
  !state.objectPendingBody

def updateDelegateContext (state : DelegateBraceState) (kind : Kind) : DelegateBraceState :=
  let sawBy :=
    if kind == .byKeyword then true
    else if kind == .comma && endsDelegateSupertypeEntry state then false
    else state.sawBy
  let pending := (state.objectPendingBody || (sawBy && kind == .objectKeyword)) && kind != .openBrace
  { state with sawBy, objectPendingBody := pending }

def stepDelegateBraces (state : DelegateBraceState) (previous kind : Kind)
    (atTopLevel stackTop : Bool) : DelegateBraceState × DelegateParenEdit :=
  let state := if atTopLevel then updateDelegateContext state kind else state
  if state.sawBy then
    match kind with
    | .openParen => (state, .push (opensControlCondition previous))
    | .closeParen => ({ state with closedControlParen := stackTop }, .pop)
    | _ => (state, .unchanged)
  else (state, .unchanged)

theorem noByLeavesBraceToDeclaration
    (inactive : state.sawBy = false) :
    continuesDelegateBrace state previous = false := by
  simp [continuesDelegateBrace, inactive]

theorem delegateObjectOwnsBrace
    (active : state.sawBy = true) :
    continuesDelegateBrace (stepDelegateBraces state previous .objectKeyword true stackTop).1 .objectKeyword =
      true := by
  simp [stepDelegateBraces, updateDelegateContext, active, continuesDelegateBrace]

theorem delegateConditionPushesControlMarker (state : DelegateBraceState) :
    (stepDelegateBraces { state with sawBy := true } .ifKeyword .openParen top stackTop).2 = .push true := by
  cases top <;> simp [stepDelegateBraces, updateDelegateContext, opensControlCondition]

theorem delegateCallPushesOrdinaryMarker (state : DelegateBraceState) :
    (stepDelegateBraces { state with sawBy := true } .identifier .openParen top stackTop).2 = .push false := by
  cases top <;> simp [stepDelegateBraces, updateDelegateContext, opensControlCondition]

theorem delegateCloseUsesMatchingMarker
    (active : state.sawBy = true) (ordinary : state.objectPendingBody = false) :
    continuesDelegateBrace (stepDelegateBraces state previous .closeParen top stackTop).1 .closeParen =
      stackTop := by
  cases top <;> simp [stepDelegateBraces, updateDelegateContext, active, ordinary, continuesDelegateBrace]

theorem inactiveTokenDoesNotChangeTracker
    (notBy : kind ≠ .byKeyword) :
    stepDelegateBraces {} previous kind top stackTop = ({}, .unchanged) := by
  cases top <;> simp [stepDelegateBraces, updateDelegateContext, endsDelegateSupertypeEntry, notBy]

private def bit (enabled : Bool) (mask : UInt8) : UInt8 :=
  if enabled then mask else 0

@[export kswiftk_lean_step_delegate_braces]
def stepDelegateBracesFrom (flags previous current options : UInt8) : UInt8 :=
  let state : DelegateBraceState := ⟨flags &&& 1 != 0, flags &&& 2 != 0, flags &&& 4 != 0⟩
  let kind := decodeKind current
  let (next, edit) := stepDelegateBraces state (decodeKind previous) kind
    (options &&& 1 != 0) (options &&& 2 != 0)
  let stackEdit : UInt8 := match edit with
    | .unchanged => 0 | .pop => 16 | .push false => 32 | .push true => 48
  bit next.sawBy 1 ||| bit (!endsDelegateSupertypeEntry next) 2 |||
    bit next.closedControlParen 4 ||| bit (continuesDelegateBrace next kind) 8 ||| stackEdit

end TypeArguments.FFI

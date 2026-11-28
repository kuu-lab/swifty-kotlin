import ParserProofs.Runtime.DelegateBraces

set_option warningAsError true

namespace TypeArguments.FFI

structure SupertypeScanState where
  angles : Nat := 0
  depth : GroupDepth := {}
  delegate : DelegateBraceState := {}
  previous : Kind := .other
  markers : List Bool := []

def SupertypeScanState.atTopLevel (state : SupertypeScanState) : Bool :=
  state.angles == 0 && state.depth.paren == 0 && state.depth.bracket == 0 && state.depth.brace == 0

inductive SupertypeAction where
  | stop | separator | take

def supertypeAction (state : SupertypeScanState) (kind : Kind) : SupertypeAction :=
  if kind == .eof then .stop
  else if state.atTopLevel then
    match kind with
    | .semicolon | .whereKeyword => .stop
    | .openBrace => if continuesDelegateBrace state.delegate state.previous then .take else .stop
    | .comma => if endsDelegateSupertypeEntry state.delegate then .separator else .take
    | _ => .take
  else .take

def SupertypeScanState.advance (state : SupertypeScanState) (kind : Kind) : SupertypeScanState :=
  let (delegate, edit) := stepDelegateBraces state.delegate state.previous kind state.atTopLevel
    (state.markers.headD false)
  let markers := match edit with
    | .unchanged => state.markers
    | .pop => state.markers.drop 1
    | .push marker => marker :: state.markers
  let angles := match kind with
    | .openAngle => state.angles + 1
    | .closeAngle => state.angles - 1
    | _ => state.angles
  ⟨angles, state.depth.step kind, delegate, kind, markers⟩

def scanSupertypeEntry (input : Input) (index : Nat) (state : SupertypeScanState) :
    Nat → Nat × Bool
  | 0 => (index, false)
  | fuel + 1 =>
    let kind := (input.get index).kind
    match supertypeAction state kind with
    | .stop => (index, false)
    | .separator => (index, true)
    | .take => scanSupertypeEntry input (index + 1) (state.advance kind) fuel

theorem commaSplitsSupertypeIff :
    supertypeAction state .comma = .separator ↔
      state.atTopLevel = true ∧ state.delegate.objectPendingBody = false := by
  cases top : state.atTopLevel <;> cases pending : state.delegate.objectPendingBody <;>
    simp [supertypeAction, top, endsDelegateSupertypeEntry, pending]

theorem supertypeCommaInsideGroupIsTaken (nested : state.atTopLevel = false) :
    supertypeAction state .comma = .take := by
  simp [supertypeAction, nested]

theorem supertypeCommaInsideAnglesIsTaken (nested : state.angles ≠ 0) :
    supertypeAction state .comma = .take := by
  simp [supertypeAction, SupertypeScanState.atTopLevel, nested]

theorem supertypeCommaInsideDelegateObjectIsTaken (pending : state.delegate.objectPendingBody = true) :
    supertypeAction state .comma = .take := by
  cases top : state.atTopLevel <;> simp [supertypeAction, top, endsDelegateSupertypeEntry, pending]

theorem supertypeScanLeavesDeclarationBrace
    (kind : (input.get index).kind = .openBrace)
    (top : state.atTopLevel = true)
    (body : continuesDelegateBrace state.delegate state.previous = false) :
    scanSupertypeEntry input index state fuel = (index, false) := by
  cases fuel <;> simp [scanSupertypeEntry, supertypeAction, kind, top, body]

inductive SupertypePrefix (input : Input) : Nat → SupertypeScanState → Nat → SupertypeScanState → Nat → Prop
  | empty : SupertypePrefix input index state index state 0
  | next
      (take : supertypeAction state (input.get index).kind = .take)
      (rest : SupertypePrefix input (index + 1) (state.advance (input.get index).kind) stop final count) :
      SupertypePrefix input index state stop final (count + 1)

theorem supertypeScanTraversesPrefix
    (path : SupertypePrefix input start initial stop final count) :
    scanSupertypeEntry input start initial (count + fuel) = scanSupertypeEntry input stop final fuel := by
  induction path with
  | empty => simp
  | @next state index stop final count take rest ih =>
    have fuelEq : count + 1 + fuel = count + fuel + 1 := by omega
    rw [fuelEq, scanSupertypeEntry, take]
    exact ih

theorem supertypeScanDoesNotPassEOF
    (kind : (input.get eofIndex).kind = .eof) (before : index ≤ eofIndex) :
    (scanSupertypeEntry input index state fuel).1 ≤ eofIndex := by
  induction fuel generalizing index state with
  | zero => simpa [scanSupertypeEntry] using before
  | succ fuel ih =>
    by_cases atEOF : index = eofIndex
    · subst index
      simp [scanSupertypeEntry, supertypeAction, kind]
    · cases action : supertypeAction state (input.get index).kind with
      | stop | separator => simpa [scanSupertypeEntry, action] using before
      | take =>
        rw [scanSupertypeEntry, action]
        exact ih (by omega)

end TypeArguments.FFI

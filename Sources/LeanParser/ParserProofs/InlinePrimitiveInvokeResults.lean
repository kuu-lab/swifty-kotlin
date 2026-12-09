import Std.Data.HashMap

set_option warningAsError true

namespace ParserProofs.InlinePrimitiveInvokeResults

abbrev ExprID := UInt64
abbrev TypeID := UInt64

inductive Operation where
  | constant (result : ExprID) (parameterReturn : Option TypeID)
  | copy (result source : ExprID)
  | redefine (result : ExprID)
  | call (result callback thrown : Option ExprID) (parameterReturn : Option TypeID)
  | virtualCall (result thrown : Option ExprID)

inductive Fact where
  | callback (returnType : TypeID)
  | invokeResult (type : TypeID)

abbrev State := Std.HashMap ExprID Fact

def callbackReturn (state : State) (expr : ExprID) : Option TypeID :=
  match state[expr]? with
  | some (.callback type) => some type
  | _ => none

private def eraseIfPresent (state : State) (expr : Option ExprID) : State :=
  expr.elim state state.erase

def step (state : State) (operation : Operation) : State :=
  match operation with
  | .constant result (some type) => state.insert result (.callback type)
  | .constant result none | .redefine result => state.erase result
  | .copy result source =>
    match callbackReturn state source with
    | some type => state.insert result (.callback type)
    | none => state.erase result
  | .call result callback thrown parameterReturn =>
    let state := eraseIfPresent state thrown
    match result with
    | none => state
    | some result =>
      let state := state.erase result
      match (callback.bind (callbackReturn state)).or parameterReturn with
      | some type => state.insert result (.invokeResult type)
      | none => state
  | .virtualCall result thrown => eraseIfPresent (eraseIfPresent state result) thrown

theorem selfCopy_preserves_callback (state : State) (expr : ExprID) (type : TypeID)
    (known : state[expr]? = some (.callback type)) :
    (step state (.copy expr expr))[expr]? = some (.callback type) := by
  simp [step, callbackReturn, known]

theorem selfCopy_clears_invokeResult (state : State) (expr : ExprID) (type : TypeID)
    (known : state[expr]? = some (.invokeResult type)) :
    (step state (.copy expr expr))[expr]? = none := by
  simp [step, callbackReturn, known]

theorem call_withResultAsCallback (state : State) (expr : ExprID) (type : TypeID) :
    (step state (.call (some expr) (some expr) none (some type)))[expr]? =
      some (.invokeResult type) := by
  simp [step, eraseIfPresent, callbackReturn, Option.or]

theorem call_withoutResult_erasesThrown (state : State) (expr : ExprID)
    (callback : Option ExprID) (parameterReturn : Option TypeID) :
    (step state (.call none callback (some expr) parameterReturn))[expr]? = none := by
  simp [step, eraseIfPresent]

theorem virtualCall_erasesAliasedOutputs (state : State) (expr : ExprID) :
    (step state (.virtualCall (some expr) (some expr)))[expr]? = none := by
  simp [step, eraseIfPresent]

end ParserProofs.InlinePrimitiveInvokeResults

import Std.Data.HashSet.Lemmas

namespace ParserProofs.BuilderReceiverConstraints

def sessionIsOpen (finalized memberExtension : Bool) (classParameters : UInt64) : Bool :=
  !finalized && (!memberExtension || classParameters > 0)

def isCaptured (parameter : UInt64) : Bool :=
  parameter >= 0x100000000

def referencesSession (sessionSymbols receiverSymbols : Array UInt64) : Bool :=
  receiverSymbols.any (fun parameter => !isCaptured parameter && sessionSymbols.contains parameter)

structure ConstraintFacts where
  variables : Array UInt64
  parameters : Array UInt64
  deriving Inhabited

def isAllowed (sessionSymbols : Array UInt64) (constraint : ConstraintFacts) : Bool :=
  constraint.parameters.all (fun parameter => isCaptured parameter || sessionSymbols.contains parameter)

def referencesVariable (sessionVariables : Array UInt64) (constraint : ConstraintFacts) : Bool :=
  constraint.variables.any sessionVariables.contains

def allowedRows (sessionSymbols : Array UInt64) (constraints : List ConstraintFacts) :
    List (ConstraintFacts × Nat) :=
  constraints.zipIdx.filter (fun row => isAllowed sessionSymbols row.1)

def select (sessionSymbols sessionVariables : Array UInt64) (constraints : List ConstraintFacts) :
    List Nat :=
  let allowed := allowedRows sessionSymbols constraints
  if allowed.any (fun row => referencesVariable sessionVariables row.1)
  then allowed.map Prod.snd
  else []

private def selectFast (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts) : List Nat :=
  let symbolSet := Std.HashSet.ofList sessionSymbols.toList
  let variableSet := Std.HashSet.ofList sessionVariables.toList
  let allowed := constraints.zipIdx.filter fun row =>
    row.1.parameters.all fun parameter => isCaptured parameter || symbolSet.contains parameter
  if allowed.any fun row => row.1.variables.any variableSet.contains
  then allowed.map Prod.snd
  else []

@[csimp] private theorem select_eq_fast : @select = @selectFast := by
  funext sessionSymbols sessionVariables constraints
  simp only [select, selectFast, allowedRows, isAllowed, referencesVariable]
  have hallowed :
      constraints.zipIdx.filter (fun row =>
        row.1.parameters.all (fun parameter =>
          isCaptured parameter || (Std.HashSet.ofList sessionSymbols.toList).contains parameter)) =
      constraints.zipIdx.filter (fun row =>
        row.1.parameters.all (fun parameter =>
          isCaptured parameter || sessionSymbols.contains parameter)) := by
    apply List.filter_congr
    intro row _
    have hp :
        (fun parameter =>
          isCaptured parameter || (Std.HashSet.ofList sessionSymbols.toList).contains parameter) =
        (fun parameter =>
          isCaptured parameter || sessionSymbols.contains parameter) := by
      funext parameter
      simp
    rw [hp]
  rw [hallowed]
  have hvar :
      (fun row : ConstraintFacts × Nat =>
        row.1.variables.any (Std.HashSet.ofList sessionVariables.toList).contains) =
      (fun row : ConstraintFacts × Nat =>
        row.1.variables.any sessionVariables.contains) := by
    funext row
    have hv :
        (Std.HashSet.ofList sessionVariables.toList).contains = sessionVariables.contains := by
      funext v
      simp
    rw [hv]
  rw [hvar]
  rfl

theorem finalized_session_rejects (memberExtension : Bool) (classParameters : UInt64) :
    sessionIsOpen true memberExtension classParameters = false := by
  simp [sessionIsOpen]

theorem member_extension_requires_class_parameters (finalized : Bool) :
    sessionIsOpen finalized true 0 = false := by
  cases finalized <;> decide

theorem allowed_rows_preserve_order (sessionSymbols : Array UInt64)
    (constraints : List ConstraintFacts) :
    (allowedRows sessionSymbols constraints).Sublist constraints.zipIdx :=
  List.filter_sublist

theorem allowed_row_has_no_foreign_parameter (sessionSymbols : Array UInt64)
    (constraints : List ConstraintFacts) {row : ConstraintFacts × Nat}
    (h : row ∈ allowedRows sessionSymbols constraints) :
    isAllowed sessionSymbols row.1 = true :=
  (List.mem_filter.mp h).2

theorem no_session_evidence_rejects_batch (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts)
    (h : (allowedRows sessionSymbols constraints).any
      (fun row => referencesVariable sessionVariables row.1) = false) :
    select sessionSymbols sessionVariables constraints = [] := by
  simp [select, h]

theorem session_evidence_selects_all_allowed_rows (sessionSymbols sessionVariables : Array UInt64)
    (constraints : List ConstraintFacts)
    (h : (allowedRows sessionSymbols constraints).any
      (fun row => referencesVariable sessionVariables row.1) = true) :
    select sessionSymbols sessionVariables constraints =
      (allowedRows sessionSymbols constraints).map Prod.snd := by
  simp [select, h]

end ParserProofs.BuilderReceiverConstraints

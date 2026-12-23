import Std.Data.HashSet.Lemmas

section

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

end

section

namespace ParserProofs.ReceiverConstraintFeasibility

def mergeBounds (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  signatureBounds ++ symbolBounds.filter (fun bound => !signatureBounds.contains bound)

private def mergeBoundsFast (signatureBounds symbolBounds : List UInt64) : List UInt64 :=
  let seen := Std.HashSet.ofList signatureBounds
  signatureBounds ++ symbolBounds.filter (fun bound => !seen.contains bound)

@[csimp] private theorem mergeBounds_eq_fast : @mergeBounds = @mergeBoundsFast := by
  funext signatureBounds symbolBounds
  simp only [mergeBounds, mergeBoundsFast]
  have hfilter :
      symbolBounds.filter (fun bound => !(Std.HashSet.ofList signatureBounds).contains bound) =
        symbolBounds.filter (fun bound => !signatureBounds.contains bound) := by
    apply List.filter_congr
    intro bound _
    simp
  rw [hfilter]

theorem signatureBoundsArePrefix (signatureBounds symbolBounds : List UInt64) :
    (mergeBounds signatureBounds symbolBounds).take signatureBounds.length = signatureBounds := by
  simp [mergeBounds]

theorem onlyNewSymbolBoundsAreAppended (signatureBounds symbolBounds : List UInt64) :
    bound ∈ (mergeBounds signatureBounds symbolBounds).drop signatureBounds.length ↔
      bound ∈ symbolBounds ∧ bound ∉ signatureBounds := by
  simp [mergeBounds, List.mem_filter]

inductive Comparison where
  | accept
  | nominal
  | structural

def comparison (unresolvedBound : Bool) (actualHead targetHead : Option UInt32) : Comparison :=
  if unresolvedBound then .accept
  else match actualHead, targetHead with
    | some actual, some target => if actual == target then .accept else .nominal
    | _, _ => .structural

theorem unresolvedBoundIsFeasible (actualHead targetHead : Option UInt32) :
    comparison true actualHead targetHead = .accept := rfl

theorem distinctNominalHeadsUseNominalComparison (actual target : UInt32) (h : actual ≠ target) :
    comparison false (some actual) (some target) = .nominal := by
  simp [comparison, h]

theorem missingActualHeadUsesStructuralComparison (targetHead : Option UInt32) :
    comparison false none targetHead = .structural := rfl

theorem missingTargetHeadUsesStructuralComparison (actualHead : Option UInt32) :
    comparison false actualHead none = .structural := by
  cases actualHead <;> rfl

end ParserProofs.ReceiverConstraintFeasibility

end

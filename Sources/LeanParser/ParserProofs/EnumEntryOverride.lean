namespace ParserProofs.EnumEntryOverride

inductive Observation where
  | hasCandidates (value : Bool)
  | isFunction (value : Bool)
  | hasSourceBackedFunction (value : Bool)
  | hasCompleteFunctionIndex (value : Bool)
  | hasCompleteOtherMemberIndex (value : Bool)
  | hasFunctionNamesake (value : Bool)
  | parentIsOverridable (value : Option Bool)

inductive Action where
  | checkParent
  | checkMemberKind
  | checkSourceBackedFunction
  | checkFunctionIndex
  | checkOtherMemberIndex
  | checkFunctionNamesake
  | reportOverrideNothing
  | reportFinalParent
  | finish
  deriving DecidableEq

def next : Observation → Action
  | .hasCandidates value => if value then .checkParent else .checkMemberKind
  | .isFunction value => if value then .checkSourceBackedFunction else .checkOtherMemberIndex
  | .hasSourceBackedFunction value => if value then .reportOverrideNothing else .checkFunctionIndex
  | .hasCompleteFunctionIndex value => if value then .checkFunctionNamesake else .finish
  | .hasCompleteOtherMemberIndex value => if value then .reportOverrideNothing else .finish
  | .hasFunctionNamesake value => if value then .finish else .reportOverrideNothing
  | .parentIsOverridable (some false) => .reportFinalParent
  | .parentIsOverridable _ => .checkParent

theorem reportsOverrideNothingForFunction (sourceBacked complete namesake : Bool) :
    (match next (.hasSourceBackedFunction sourceBacked) with
    | .checkFunctionIndex =>
      match next (.hasCompleteFunctionIndex complete) with
      | .checkFunctionNamesake => next (.hasFunctionNamesake namesake)
      | action => action
    | action => action) = .reportOverrideNothing ↔
      sourceBacked = true ∨ (complete = true ∧ namesake = false) := by
  cases sourceBacked <;> cases complete <;> cases namesake <;> decide

theorem reportsOverrideNothingForOtherMember (complete : Bool) :
    next (.hasCompleteOtherMemberIndex complete) = .reportOverrideNothing ↔ complete = true := by
  cases complete <;> decide

theorem selectsResolvedFinalParent (overridable : Option Bool) :
    next (.parentIsOverridable overridable) = .reportFinalParent ↔ overridable = some false := by
  cases overridable with
  | none => decide
  | some value => cases value <;> decide

end ParserProofs.EnumEntryOverride

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.EnumEntryStorageDecision

inductive ExpressionKind where
  | other
  | literal
  | unary
  deriving DecidableEq, Repr

structure Input where
  hasVararg : Bool
  hasMutableStoredProperty : Bool
  hasNonPrimaryConstructorBinding : Bool
  hasClassInitBlock : Bool
  hasEntryInitBlock : Bool
  hasEnumBodyStoredProperty : Bool
  hasEntryBodyProperty : Bool
  hasEntryBodyGetter : Bool
  expressionShapes : List (List ExpressionKind)
  deriving Repr

def isPureLiteralExpr : List ExpressionKind → Bool
  | [] => false
  | .unary :: rest => isPureLiteralExpr rest
  | [.literal] => true
  | _ => false

def needsStorage (input : Input) : Bool :=
  input.hasVararg
    || input.hasMutableStoredProperty
    || input.hasNonPrimaryConstructorBinding
    || input.hasClassInitBlock
    || input.hasEntryInitBlock
    || input.hasEnumBodyStoredProperty
    || input.hasEntryBodyProperty
    || input.hasEntryBodyGetter
    || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)

def emptyInput : Input := {
  hasVararg := false
  hasMutableStoredProperty := false
  hasNonPrimaryConstructorBinding := false
  hasClassInitBlock := false
  hasEntryInitBlock := false
  hasEnumBodyStoredProperty := false
  hasEntryBodyProperty := false
  hasEntryBodyGetter := false
  expressionShapes := []
}

theorem literal_shapes_keep_fast_path :
    needsStorage { emptyInput with
      expressionShapes := [[.literal], [.unary, .unary, .literal]]
    } = false := by decide

theorem nonliteral_default_requires_storage :
    needsStorage { emptyInput with expressionShapes := [[.unary, .other]] } = true := by decide

theorem mutable_property_requires_storage :
    needsStorage { emptyInput with hasMutableStoredProperty := true } = true := by decide

theorem vararg_requires_storage :
    needsStorage { emptyInput with hasVararg := true } = true := by decide

theorem all_storage_reasons_are_preserved (input : Input) :
    needsStorage input =
      (input.hasVararg
        || input.hasMutableStoredProperty
        || input.hasNonPrimaryConstructorBinding
        || input.hasClassInitBlock
        || input.hasEntryInitBlock
        || input.hasEnumBodyStoredProperty
        || input.hasEntryBodyProperty
        || input.hasEntryBodyGetter
        || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)) := by
  rfl

end ParserProofs.EnumEntryStorageDecision
end

section
set_option warningAsError true

namespace ParserProofs.ImportedEnumEnsureInitPlan

inductive Choice where
  | importedEnsureInit (symbol : UInt32)
  | legacyCompanionInit (symbol : UInt32)
  | none
  deriving DecidableEq

def resolve (enumEnsureInit companionLazyInit : Option UInt32) : Choice :=
  match enumEnsureInit with
  | some symbol => .importedEnsureInit symbol
  | none =>
    match companionLazyInit with
    | some symbol => .legacyCompanionInit symbol
    | none => .none

theorem imported_enum_ensure_init_precedes_companion
    (enumInit companionInit : UInt32) :
    resolve (some enumInit) (some companionInit) = .importedEnsureInit enumInit := by
  rfl

theorem missing_enum_ensure_init_uses_legacy_companion
    (companionInit : UInt32) :
    resolve none (some companionInit) = .legacyCompanionInit companionInit := by
  rfl

theorem missing_initializers_keep_existing_path :
    resolve none none = .none := by
  rfl

end ParserProofs.ImportedEnumEnsureInitPlan
end

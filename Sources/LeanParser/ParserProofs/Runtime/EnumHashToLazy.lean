set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.EnumHashCode

structure Input where
  enumHashCodeName : UInt8
  anyHashCodeLink : UInt8
  hasFirstArgument : UInt8
  receiver : UInt32
  firstArgument : UInt32
  enumClass : UInt8
  nonNullClass : UInt8
  classID : UInt64

structure Result where
  emit : UInt8

def eligible (input : Input) : Bool :=
  input.enumHashCodeName == 1 && input.anyHashCodeLink == 1 &&
  input.hasFirstArgument == 1 && input.receiver == input.firstArgument &&
  input.enumClass == 1 && input.nonNullClass == 1 && input.classID != 0

-- @describe scalar ParserProofs.Runtime.EnumHashCode.run
def run (input : Input) : Result :=
  if eligible input then ⟨1⟩ else ⟨0⟩

theorem emit_iff (input : Input) :
    (run input).emit = 1 ↔
      input.enumHashCodeName = 1 ∧ input.anyHashCodeLink = 1 ∧
      input.hasFirstArgument = 1 ∧ input.receiver = input.firstArgument ∧
      input.enumClass = 1 ∧ input.nonNullClass = 1 ∧ input.classID ≠ 0 := by
  unfold run
  split <;> simp_all [eligible, and_assoc]

end ParserProofs.Runtime.EnumHashCode
end

section
section
namespace ParserProofs.Runtime.EnumLazyInitGuard

structure Candidates where
  enumEnsureInit : Option UInt32
  localCompanionInit : Option UInt32
  importedCompanionInit : Option UInt32
  entryMarker : Option UInt32

structure Choice where
  route : UInt8
  symbol : UInt32

def select (candidates : Candidates) : Choice :=
  match candidates.enumEnsureInit with
  | some symbol => ⟨1, symbol⟩
  | none =>
    match candidates.localCompanionInit with
    | some symbol => ⟨2, symbol⟩
    | none =>
      match candidates.importedCompanionInit with
      | some symbol => ⟨3, symbol⟩
      | none =>
        match candidates.entryMarker with
        | some symbol => ⟨4, symbol⟩
        | none => ⟨0, 0⟩

theorem enum_ensure_init_precedes_companion_and_marker
    (ensure localSymbol imported marker : UInt32) :
    select ⟨some ensure, some localSymbol, some imported, some marker⟩ = ⟨1, ensure⟩ := by
  rfl

theorem local_companion_precedes_imported_and_marker
    (localSymbol imported marker : UInt32) :
    select ⟨none, some localSymbol, some imported, some marker⟩ = ⟨2, localSymbol⟩ := by
  rfl

theorem imported_companion_precedes_marker (imported marker : UInt32) :
    select ⟨none, none, some imported, some marker⟩ = ⟨3, imported⟩ := by
  rfl

theorem entry_marker_is_fallback (marker : UInt32) :
    select ⟨none, none, none, some marker⟩ = ⟨4, marker⟩ := by
  rfl

theorem no_candidates_produce_no_guard :
    select ⟨none, none, none, none⟩ = ⟨0, 0⟩ := by
  rfl

end ParserProofs.Runtime.EnumLazyInitGuard
end

section
namespace ParserProofs.Runtime.EnumStdlibExpansion

structure Input where
  stdlibKind : UInt8
  argumentCount : UInt64
  concreteEnumTypeArgument : Bool
  hasCompanionTarget : Bool
  companionValueOfTarget : Bool
  enumValueOfTarget : Bool

structure Result where
  plan : UInt8
  target : UInt8

-- @describe scalar ParserProofs.Runtime.EnumStdlibExpansion.run
def run (input : Input) : Result :=
  if !input.concreteEnumTypeArgument then ⟨0, 0⟩
  else if input.stdlibKind == 1 then
    if input.argumentCount == 0 then ⟨1, 0⟩ else ⟨0, 0⟩
  else if input.stdlibKind == 2 then
    if input.argumentCount == 0 then ⟨2, 0⟩ else ⟨0, 0⟩
  else if input.stdlibKind == 3 && input.argumentCount == 1 then
    if input.hasCompanionTarget then
      if input.companionValueOfTarget then ⟨3, 1⟩ else ⟨0, 0⟩
    else if input.enumValueOfTarget then ⟨3, 2⟩ else ⟨0, 0⟩
  else ⟨0, 0⟩

theorem selects_enum_values
    (input : Input)
    (hKind : input.stdlibKind = 1)
    (hArity : input.argumentCount = 0)
    (hType : input.concreteEnumTypeArgument = true) :
    (run input).plan = 1 := by
  simp [run, hKind, hArity, hType]

theorem selects_companion_value_of
    (input : Input)
    (hKind : input.stdlibKind = 3)
    (hArity : input.argumentCount = 1)
    (hType : input.concreteEnumTypeArgument = true)
    (hCompanion : input.hasCompanionTarget = true)
    (hTarget : input.companionValueOfTarget = true) :
    run input = ⟨3, 1⟩ := by
  simp [run, hKind, hArity, hType, hCompanion, hTarget]

theorem selects_enum_value_of_fallback
    (input : Input)
    (hKind : input.stdlibKind = 3)
    (hArity : input.argumentCount = 1)
    (hType : input.concreteEnumTypeArgument = true)
    (hNoCompanion : input.hasCompanionTarget = false)
    (hTarget : input.enumValueOfTarget = true) :
    run input = ⟨3, 2⟩ := by
  simp [run, hKind, hArity, hType, hNoCompanion, hTarget]

end ParserProofs.Runtime.EnumStdlibExpansion
end

section
namespace ParserProofs.Runtime.EnumStringConversion

inductive Target where
  | unchanged
  | classDispatch
  | directOverride
  | baseDispatch
  | ordinalFallback
  deriving DecidableEq

structure Input where
  hasClassDispatch : Bool
  hasDirectOverride : Bool
  hasBaseDispatch : Bool
  hasOrdinalFallback : Bool

structure Result where
  target : Target

-- @describe scalar ParserProofs.Runtime.EnumStringConversion.run
def run (input : Input) : Result :=
  if input.hasClassDispatch then ⟨.classDispatch⟩
  else if input.hasDirectOverride then ⟨.directOverride⟩
  else if input.hasBaseDispatch then ⟨.baseDispatch⟩
  else if input.hasOrdinalFallback then ⟨.ordinalFallback⟩
  else ⟨.unchanged⟩

theorem classDispatchWins (input : Input) (present : input.hasClassDispatch = true) :
    (run input).target = .classDispatch := by
  simp [run, present]

theorem directOverrideWins (input : Input) (noClassDispatch : input.hasClassDispatch = false)
    (present : input.hasDirectOverride = true) : (run input).target = .directOverride := by
  simp [run, noClassDispatch, present]

theorem baseDispatchWins (input : Input) (noClassDispatch : input.hasClassDispatch = false)
    (noDirectOverride : input.hasDirectOverride = false) (present : input.hasBaseDispatch = true) :
    (run input).target = .baseDispatch := by
  simp [run, noClassDispatch, noDirectOverride, present]

theorem ordinalFallbackWins (input : Input) (noClassDispatch : input.hasClassDispatch = false)
    (noDirectOverride : input.hasDirectOverride = false) (noBaseDispatch : input.hasBaseDispatch = false)
    (present : input.hasOrdinalFallback = true) : (run input).target = .ordinalFallback := by
  simp [run, noClassDispatch, noDirectOverride, noBaseDispatch, present]

theorem keepsOriginalCall : (run ⟨false, false, false, false⟩).target = .unchanged := by decide

end ParserProofs.Runtime.EnumStringConversion
end

namespace ParserProofs.Runtime.EnumLazyInitGuardDecision

open ParserProofs.Runtime.EnumLazyInitGuard

structure Input where
  enumEnsureInit : Option UInt32
  localCompanionInit : Option UInt32
  importedCompanionInit : Option UInt32
  entryMarker : Option UInt32

structure Result where
  route : UInt8
  symbol : UInt32

-- @describe scalar ParserProofs.Runtime.EnumLazyInitGuardDecision.run
def run (input : Input) : Result :=
  let candidates : Candidates := {
    enumEnsureInit := input.enumEnsureInit
    localCompanionInit := input.localCompanionInit
    importedCompanionInit := input.importedCompanionInit
    entryMarker := input.entryMarker
  }
  let choice := select candidates
  ⟨choice.route, choice.symbol⟩

end ParserProofs.Runtime.EnumLazyInitGuardDecision
end

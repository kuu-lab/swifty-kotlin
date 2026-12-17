set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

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
  concreteEnumTypeArgument : UInt8
  hasCompanionTarget : UInt8
  companionValueOfTarget : UInt8
  enumValueOfTarget : UInt8

structure Result where
  plan : UInt8
  target : UInt8

-- @describe scalar ParserProofs.Runtime.EnumStdlibExpansion.run
def run (input : Input) : Result :=
  if input.concreteEnumTypeArgument != 1 then ⟨0, 0⟩
  else if input.stdlibKind == 1 then
    if input.argumentCount == 0 then ⟨1, 0⟩ else ⟨0, 0⟩
  else if input.stdlibKind == 2 then
    if input.argumentCount == 0 then ⟨2, 0⟩ else ⟨0, 0⟩
  else if input.stdlibKind == 3 && input.argumentCount == 1 then
    if input.hasCompanionTarget == 1 then
      if input.companionValueOfTarget == 1 then ⟨3, 1⟩ else ⟨0, 0⟩
    else if input.enumValueOfTarget == 1 then ⟨3, 2⟩ else ⟨0, 0⟩
  else ⟨0, 0⟩

theorem selects_enum_values
    (input : Input)
    (hKind : input.stdlibKind = 1)
    (hArity : input.argumentCount = 0)
    (hType : input.concreteEnumTypeArgument = 1) :
    (run input).plan = 1 := by
  simp [run, hKind, hArity, hType]

theorem selects_companion_value_of
    (input : Input)
    (hKind : input.stdlibKind = 3)
    (hArity : input.argumentCount = 1)
    (hType : input.concreteEnumTypeArgument = 1)
    (hCompanion : input.hasCompanionTarget = 1)
    (hTarget : input.companionValueOfTarget = 1) :
    run input = ⟨3, 1⟩ := by
  simp [run, hKind, hArity, hType, hCompanion, hTarget]

theorem selects_enum_value_of_fallback
    (input : Input)
    (hKind : input.stdlibKind = 3)
    (hArity : input.argumentCount = 1)
    (hType : input.concreteEnumTypeArgument = 1)
    (hNoCompanion : input.hasCompanionTarget = 0)
    (hTarget : input.enumValueOfTarget = 1) :
    run input = ⟨3, 2⟩ := by
  simp [run, hKind, hArity, hType, hNoCompanion, hTarget]

end ParserProofs.Runtime.EnumStdlibExpansion
end

section
namespace ParserProofs.Runtime.EnumStringConversion

structure Input where
  hasClassDispatch : UInt8
  hasDirectOverride : UInt8
  hasBaseDispatch : UInt8
  hasOrdinalFallback : UInt8

structure Result where
  target : UInt8

-- @describe scalar ParserProofs.Runtime.EnumStringConversion.run
def run (input : Input) : Result :=
  if input.hasClassDispatch ≠ 0 then ⟨1⟩
  else if input.hasDirectOverride ≠ 0 then ⟨2⟩
  else if input.hasBaseDispatch ≠ 0 then ⟨3⟩
  else if input.hasOrdinalFallback ≠ 0 then ⟨4⟩
  else ⟨0⟩

theorem classDispatchWins (input : Input) (present : input.hasClassDispatch ≠ 0) :
    (run input).target = 1 := by
  simp [run, present]

theorem directOverrideWins (input : Input) (noClassDispatch : input.hasClassDispatch = 0)
    (present : input.hasDirectOverride ≠ 0) : (run input).target = 2 := by
  simp [run, noClassDispatch, present]

theorem baseDispatchWins (input : Input) (noClassDispatch : input.hasClassDispatch = 0)
    (noDirectOverride : input.hasDirectOverride = 0) (present : input.hasBaseDispatch ≠ 0) :
    (run input).target = 3 := by
  simp [run, noClassDispatch, noDirectOverride, present]

theorem ordinalFallbackWins (input : Input) (noClassDispatch : input.hasClassDispatch = 0)
    (noDirectOverride : input.hasDirectOverride = 0) (noBaseDispatch : input.hasBaseDispatch = 0)
    (present : input.hasOrdinalFallback ≠ 0) : (run input).target = 4 := by
  simp [run, noClassDispatch, noDirectOverride, noBaseDispatch, present]

theorem keepsOriginalCall : (run ⟨0, 0, 0, 0⟩).target = 0 := by decide

end ParserProofs.Runtime.EnumStringConversion
end

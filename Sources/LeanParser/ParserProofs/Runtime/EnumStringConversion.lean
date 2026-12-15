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

-- @describe scalar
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

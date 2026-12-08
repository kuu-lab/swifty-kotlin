namespace ParserProofs.Runtime.EnumStringConversion

structure Input where
  hasClassDispatch : UInt8
  hasDirectOverride : UInt8
  hasBaseDispatch : UInt8
  hasOrdinalFallback : UInt8

structure Result where
  target : UInt8

-- @describe scalar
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

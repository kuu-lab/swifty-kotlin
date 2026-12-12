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

-- @describe scalar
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

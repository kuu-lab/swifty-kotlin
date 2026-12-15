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

-- @describe scalar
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

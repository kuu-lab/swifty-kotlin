namespace ParserProofs.InlineCopyTargetTypeUpdate

structure Input where
  isUnitPlaceholder : Bool
  sourceIsUnit : Bool
  sourceMatchesInlineReturn : Bool
  targetHasExpression : Bool
  targetHasType : Bool
  targetTypeMatchesSource : Bool
  deriving DecidableEq, Repr

inductive Decision where
  | keep
  | setTargetType
  | rebindTarget
  deriving DecidableEq, Repr

def shouldRetype (input : Input) : Bool :=
  if input.isUnitPlaceholder then
    !input.sourceIsUnit
  else
    input.sourceMatchesInlineReturn && !input.targetTypeMatchesSource

def decide (input : Input) : Decision :=
  if shouldRetype input then
    if input.targetHasType || !input.targetHasExpression then .rebindTarget else .setTargetType
  else
    .keep

theorem unit_placeholder_retypes_iff_non_unit (input : Input)
    (placeholder : input.isUnitPlaceholder = true) :
    shouldRetype input = !input.sourceIsUnit := by
  simp [shouldRetype, placeholder]

theorem ordinary_copy_retypes_iff_return_match_and_type_difference (input : Input)
    (notPlaceholder : input.isUnitPlaceholder = false) :
    shouldRetype input = (input.sourceMatchesInlineReturn && !input.targetTypeMatchesSource) := by
  simp [shouldRetype, notPlaceholder]

theorem retyping_known_target_rebinds (input : Input)
    (retype : shouldRetype input = true) (known : input.targetHasType = true) :
    decide input = .rebindTarget := by
  simp [decide, retype, known]

theorem retyping_missing_expression_rebinds (input : Input)
    (retype : shouldRetype input = true) (missing : input.targetHasExpression = false) :
    decide input = .rebindTarget := by
  simp [decide, retype, missing]

theorem retyping_untyped_target_sets_type (input : Input)
    (retype : shouldRetype input = true) (hasExpression : input.targetHasExpression = true)
    (untyped : input.targetHasType = false) :
    decide input = .setTargetType := by
  simp [decide, retype, hasExpression, untyped]

end ParserProofs.InlineCopyTargetTypeUpdate

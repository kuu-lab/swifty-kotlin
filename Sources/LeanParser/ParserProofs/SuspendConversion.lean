-- KUU-4906: suspend conversion source selection. Converting a value to a
-- suspend function type is possible only for a non-suspend function source;
-- already-suspend inputs and non-function sources are distinguished.

namespace ParserProofs

/-- The shape of the conversion source. -/
inductive ConversionSource where
  /-- source is a function type directly -/
  | functionType (isSuspend : Bool) (nonNull : Bool)
  /-- source is a class type with a direct non-suspend nominal function -/
  | classDirectFunction (nonNull : Bool)
  /-- source is a class type resolvable only through an inherited FunctionN interface -/
  | classInheritedOnly
  /-- source is a class type with no usable function interface -/
  | classNoFunction
  /-- source is neither a function type nor a class type -/
  | other

/-- The conversion decision. -/
inductive ConversionDecision where
  /-- conversion proceeds with the source's own function type -/
  | useDirect
  /-- conversion proceeds through the inherited non-suspend FunctionN interface -/
  | useInherited
  /-- no conversion is possible -/
  | reject

/-- The source-selection decision mirroring `suspendConversionSourceFunctionType`:
    conversion requires a suspend function target, a non-suspend non-null
    function source; class-typed sources prefer their direct function type and
    fall back to the inherited interface. -/
def conversionDecision (targetIsSuspendFunction : Bool) : ConversionSource → ConversionDecision
  | .functionType isSuspend nonNull =>
      if targetIsSuspendFunction && !isSuspend && nonNull then .useDirect else .reject
  | .classDirectFunction nonNull =>
      if targetIsSuspendFunction && nonNull then .useDirect else .reject
  | .classInheritedOnly =>
      if targetIsSuspendFunction then .useInherited else .reject
  | _ => .reject

/-- An already-suspend function source is never converted. -/
theorem suspend_source_rejected (targetIsSuspendFunction nonNull : Bool) :
    conversionDecision targetIsSuspendFunction (.functionType true nonNull) = .reject := by
  cases targetIsSuspendFunction <;> cases nonNull <;> rfl

/-- A non-function source is never converted. -/
theorem other_source_rejected (targetIsSuspendFunction : Bool) :
    conversionDecision targetIsSuspendFunction .other = .reject := rfl

/-- Without a suspend function target, nothing converts. -/
theorem no_suspend_target_rejected (source : ConversionSource) :
    conversionDecision false source = .reject := by
  cases source with
  | functionType isSuspend nonNull => cases isSuspend <;> cases nonNull <;> rfl
  | classDirectFunction nonNull => cases nonNull <;> rfl
  | classInheritedOnly => rfl
  | classNoFunction => rfl
  | other => rfl

/-- Successful conversion of a direct function type implies the source is
    non-suspend and non-null. -/
theorem direct_success_non_suspend (nonNull : Bool) :
    conversionDecision true (.functionType false nonNull) = .useDirect → nonNull = true := by
  cases nonNull <;> simp [conversionDecision]

end ParserProofs

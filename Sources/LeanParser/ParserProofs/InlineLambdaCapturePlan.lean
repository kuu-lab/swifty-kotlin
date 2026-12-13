namespace ParserProofs

structure InlineLambdaCapturePlanInput where
  hasExpressionCaptureMap : Bool
  expressionCaptureCount : UInt64
  hasSymbolCaptureMap : Bool
  symbolCaptureCount : UInt64
  hasClosureParameter : Bool
  deriving DecidableEq, Repr

structure InlineLambdaCapturePlanResult where
  captureSource : UInt8
  captureCount : UInt64
  packEnvironment : Bool
  deriving DecidableEq, Repr

def expressionCaptureSource : UInt8 := 0
def symbolCaptureSource : UInt8 := 1
def noCaptureSource : UInt8 := 2

def inlineLambdaCapturePlan (input : InlineLambdaCapturePlanInput) : InlineLambdaCapturePlanResult :=
  if input.hasExpressionCaptureMap then
    ⟨expressionCaptureSource, input.expressionCaptureCount,
      input.hasClosureParameter && input.expressionCaptureCount >= 2⟩
  else if input.hasSymbolCaptureMap then
    ⟨symbolCaptureSource, input.symbolCaptureCount,
      input.hasClosureParameter && input.symbolCaptureCount >= 2⟩
  else
    ⟨noCaptureSource, 0, false⟩

theorem expression_capture_map_has_priority (input : InlineLambdaCapturePlanInput)
    (h : input.hasExpressionCaptureMap = true) :
    (inlineLambdaCapturePlan input).captureSource = expressionCaptureSource := by
  simp [inlineLambdaCapturePlan, h]

theorem symbol_capture_map_is_fallback (input : InlineLambdaCapturePlanInput)
    (hExpression : input.hasExpressionCaptureMap = false)
    (hSymbol : input.hasSymbolCaptureMap = true) :
    (inlineLambdaCapturePlan input).captureSource = symbolCaptureSource := by
  simp [inlineLambdaCapturePlan, hExpression, hSymbol]

theorem missing_capture_maps_select_none (input : InlineLambdaCapturePlanInput)
    (hExpression : input.hasExpressionCaptureMap = false)
    (hSymbol : input.hasSymbolCaptureMap = false) :
    inlineLambdaCapturePlan input = ⟨noCaptureSource, 0, false⟩ := by
  simp [inlineLambdaCapturePlan, hExpression, hSymbol]

theorem closure_parameter_is_required_for_packing (input : InlineLambdaCapturePlanInput)
    (h : input.hasClosureParameter = false) :
    (inlineLambdaCapturePlan input).packEnvironment = false := by
  have hClosure := h
  cases input with
  | mk hasExpressionCaptureMap expressionCaptureCount hasSymbolCaptureMap symbolCaptureCount hasClosureParameter =>
    cases hasExpressionCaptureMap <;> cases hasSymbolCaptureMap <;> cases hasClosureParameter <;>
      simp_all [inlineLambdaCapturePlan]

end ParserProofs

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

section
set_option warningAsError true

namespace ParserProofs.InlineLambdaResolution

structure Producer where
  calleeNameBytes : List UInt8
  argumentSymbol : Option Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

structure Resolution where
  symbol : Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

def bytesStartWith : List UInt8 → List UInt8 → Bool
  | _, [] => true
  | [], _ :: _ => false
  | actual :: rest, expected :: expectedRest => actual == expected && bytesStartWith rest expectedRest

def isFactoryName (name : List UInt8) : Bool :=
  bytesStartWith name "kk_function_create".toUTF8.data.toList
    || name == "kk_suspend_function_create".toUTF8.data.toList

def resolveProducer (functionSymbols : List Nat) (producer : Producer) : Option Resolution :=
  match producer.argumentSymbol with
  | some symbol =>
    if isFactoryName producer.calleeNameBytes then
      if symbol ∈ functionSymbols then some ⟨symbol, producer.captureArgument⟩ else none
    else none
  | none => none

def firstProducerResolution (functionSymbols : List Nat) : List Producer → Option Resolution
  | [] => none
  | producer :: rest =>
    match resolveProducer functionSymbols producer with
    | some resolution => some resolution
    | none => firstProducerResolution functionSymbols rest

def resolve (producerCount : Nat) (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) : Option Resolution :=
  if producerCount > 1 then none
  else
    match directSymbol with
    | some symbol =>
      if symbol ∈ functionSymbols then some ⟨symbol, none⟩
      else firstProducerResolution functionSymbols producers
    | none => firstProducerResolution functionSymbols producers

theorem multiple_producers_stay_dynamic (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) :
    resolve 2 directSymbol functionSymbols producers = none := by
  rfl

theorem direct_symbol_precedes_producers (symbol : Nat) (functionSymbols : List Nat)
    (producers : List Producer) (available : symbol ∈ functionSymbols) :
    resolve 1 (some symbol) functionSymbols producers = some ⟨symbol, none⟩ := by
  simp [resolve, available]

theorem first_matching_producer_wins (functionSymbols : List Nat) (producer : Producer)
    (rest : List Producer) (resolution : Resolution)
    (matched : resolveProducer functionSymbols producer = some resolution) :
    firstProducerResolution functionSymbols (producer :: rest) = some resolution := by
  simp [firstProducerResolution, matched]

end ParserProofs.InlineLambdaResolution

end

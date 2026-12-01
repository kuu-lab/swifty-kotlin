set_option warningAsError true

namespace ParserProofs.ExternalPhysicalSignature

inductive ABIKind where
  | other
  | handle
  | intptr
  deriving BEq, DecidableEq, Repr

inductive TypeResolution where
  | original
  | any
  | int
  deriving BEq, DecidableEq, Repr

inductive PhysicalKind where
  | word
  | stringAggregate
  | outPointer
  deriving BEq, DecidableEq, Repr

structure ParameterInput where
  logicalStringAggregate : Bool
  isVararg : Bool
  abiKind : ABIKind
  deriving BEq, DecidableEq, Repr

structure SignatureInput where
  parameters : List ParameterInput
  hasRuntimeSpec : Bool
  abiParameterCountMatches : Bool
  isRawNumericComparisonHelper : Bool
  appendThrownChannel : Bool
  returnConversionLogicalStringAggregate : Bool
  returnFallbackLogicalStringAggregate : Bool
  returnABIKind : ABIKind
  deriving BEq, DecidableEq, Repr

def isHandle : ABIKind → Bool
  | .handle => true
  | .intptr => true
  | _ => false

def isIntptr : ABIKind → Bool
  | .intptr => true
  | _ => false

def resolveParameter (input : SignatureInput) (parameter : ParameterInput) : TypeResolution :=
  if parameter.isVararg then
    .any
  else if input.abiParameterCountMatches && input.isRawNumericComparisonHelper && isIntptr parameter.abiKind then
    .int
  else if input.abiParameterCountMatches && parameter.logicalStringAggregate && isHandle parameter.abiKind then
    .int
  else
    .original

def resolveReturn (input : SignatureInput) : TypeResolution :=
  if input.hasRuntimeSpec && input.isRawNumericComparisonHelper && isIntptr input.returnABIKind then
    .int
  else if input.hasRuntimeSpec && input.returnConversionLogicalStringAggregate && isHandle input.returnABIKind then
    .int
  else
    .original

def physicalKind (resolution : TypeResolution) (logicalStringAggregate : Bool) : PhysicalKind :=
  match resolution with
  | .original => if logicalStringAggregate then .stringAggregate else .word
  | .any | .int => .word

def physicalParameter (input : SignatureInput) (parameter : ParameterInput) : PhysicalKind :=
  physicalKind (resolveParameter input parameter) parameter.logicalStringAggregate

def logicalPhysicalParameters (input : SignatureInput) : List PhysicalKind :=
  input.parameters.map (physicalParameter input)

def physicalParameters (input : SignatureInput) : List PhysicalKind :=
  logicalPhysicalParameters input ++ (if input.appendThrownChannel then [.outPointer] else [])

def physicalReturn (input : SignatureInput) : PhysicalKind :=
  physicalKind (resolveReturn input) input.returnFallbackLogicalStringAggregate

theorem physical_parameter_count (input : SignatureInput) :
    (physicalParameters input).length = input.parameters.length + (if input.appendThrownChannel then 1 else 0) := by
  cases h : input.appendThrownChannel <;>
    simp [physicalParameters, logicalPhysicalParameters, h]

theorem without_thrown_channel_parameters_are_exactly_logical_order (input : SignatureInput)
    (h : input.appendThrownChannel = false) :
    physicalParameters input = logicalPhysicalParameters input := by
  simp [physicalParameters, h]

theorem thrown_channel_is_out_pointer_suffix (input : SignatureInput)
    (h : input.appendThrownChannel = true) :
    physicalParameters input = logicalPhysicalParameters input ++ [.outPointer] := by
  simp [physicalParameters, h]

theorem vararg_parameter_resolves_to_any (input : SignatureInput) (parameter : ParameterInput)
    (h : parameter.isVararg = true) :
    resolveParameter input parameter = .any := by
  simp [resolveParameter, h]

theorem raw_numeric_intptr_parameter_resolves_to_int (input : SignatureInput) (parameter : ParameterInput)
    (hnotvararg : parameter.isVararg = false)
    (hmatch : input.abiParameterCountMatches = true)
    (hraw : input.isRawNumericComparisonHelper = true)
    (hk : parameter.abiKind = .intptr) :
    resolveParameter input parameter = .int := by
  simp [resolveParameter, hnotvararg, hmatch, hraw, hk, isIntptr]

theorem string_handle_parameter_resolves_to_int (input : SignatureInput) (parameter : ParameterInput)
    (hnotvararg : parameter.isVararg = false)
    (hmatch : input.abiParameterCountMatches = true)
    (hstring : parameter.logicalStringAggregate = true)
    (hk : parameter.abiKind = .handle) :
    resolveParameter input parameter = .int := by
  cases input.isRawNumericComparisonHelper <;>
    simp [resolveParameter, hnotvararg, hmatch, hstring, hk, isHandle, isIntptr]

theorem unmodified_string_aggregate_is_structural (resolution : TypeResolution)
    (h : resolution = .original) :
    physicalKind resolution true = .stringAggregate := by
  simp [physicalKind, h]

theorem rewritten_parameter_is_word (resolution : TypeResolution) (logicalStringAggregate : Bool)
    (h : resolution ≠ .original) :
    physicalKind resolution logicalStringAggregate = .word := by
  cases resolution <;> simp at h <;> simp [physicalKind]

theorem raw_numeric_intptr_return_resolves_to_int (input : SignatureInput)
    (hspec : input.hasRuntimeSpec = true)
    (hraw : input.isRawNumericComparisonHelper = true)
    (hk : input.returnABIKind = .intptr) :
    resolveReturn input = .int := by
  simp [resolveReturn, hspec, hraw, hk, isIntptr]

theorem string_handle_return_resolves_to_int (input : SignatureInput)
    (hspec : input.hasRuntimeSpec = true)
    (hstring : input.returnConversionLogicalStringAggregate = true)
    (hk : input.returnABIKind = .handle) :
    resolveReturn input = .int := by
  cases input.isRawNumericComparisonHelper <;> simp [resolveReturn, hspec, hstring, hk, isHandle, isIntptr]

end ParserProofs.ExternalPhysicalSignature

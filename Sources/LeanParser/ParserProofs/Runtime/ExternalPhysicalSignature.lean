/-
Record-shaped external physical-signature resolution for the generated scan
binding. Input is `[parameterCount, hasRuntimeSpec, abiParameterCountMatches,
isRawNumericComparisonHelper, appendThrownChannel, returnConversionLSA,
returnFallbackLSA, returnABIKind, (logicalStringAggregate, isVararg, abiKind)...]`;
the trailing array reproduces the original encoding. Malformed input reports
valid = 0.
-/
import ParserProofs.ExternalPhysicalSignature

namespace ParserProofs.Runtime.ExternalPhysicalSignature

open ParserProofs.ExternalPhysicalSignature

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def decodeABI (word : UInt64) : ABIKind :=
  if word == 1 then .handle
  else if word == 2 then .intptr
  else .other

private def encodeResolution : TypeResolution → UInt64
  | .original => 0
  | .any => 1
  | .int => 2

private def encodePhysical : PhysicalKind → UInt64
  | .word => 0
  | .stringAggregate => 1
  | .outPointer => 2

-- @describe word
def run (input : Input) : Result :=
  let values := input.words
  if values.size < 8 then ⟨0, #[]⟩
  else
    let inputAt := fun index => values.getD index 0
    let boolAt := fun index => inputAt index != 0
    let parameterCount := (inputAt 0).toNat
    if values.size != 8 + 3 * parameterCount then ⟨0, #[]⟩
    else
      let parameters := (List.range parameterCount).map fun index =>
        let base := 8 + index * 3
        ({ logicalStringAggregate := boolAt base,
           isVararg := boolAt (base + 1),
           abiKind := decodeABI (inputAt (base + 2)) } : ParameterInput)
      let sigInput : SignatureInput := {
        parameters := parameters,
        hasRuntimeSpec := boolAt 1,
        abiParameterCountMatches := boolAt 2,
        isRawNumericComparisonHelper := boolAt 3,
        appendThrownChannel := boolAt 4,
        returnConversionLogicalStringAggregate := boolAt 5,
        returnFallbackLogicalStringAggregate := boolAt 6,
        returnABIKind := decodeABI (inputAt 7)
      }
      let physical := physicalParameters sigInput
      let resolutions := parameters.map (resolveParameter sigInput)
      ⟨1, (([UInt64.ofNat physical.length,
        encodeResolution (resolveReturn sigInput),
        encodePhysical (physicalReturn sigInput)]
          ++ physical.map encodePhysical
          ++ resolutions.map encodeResolution) : List UInt64).toArray⟩

end ParserProofs.Runtime.ExternalPhysicalSignature

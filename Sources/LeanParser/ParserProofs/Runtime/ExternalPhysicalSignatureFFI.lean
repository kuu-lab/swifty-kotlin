import ParserProofs.ExternalPhysicalSignature

set_option warningAsError true

namespace ParserProofs.Runtime.ExternalPhysicalSignatureFFI

@[extern "kswiftk_lean_externsig_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_externsig_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def boolAt (values : Array UInt64) (index : Nat) : Bool :=
  inputAt values index != 0

def decodeABI (word : UInt64) : ParserProofs.ExternalPhysicalSignature.ABIKind :=
  if word == 1 then .handle
  else if word == 2 then .intptr
  else .other

def encodeResolution : ParserProofs.ExternalPhysicalSignature.TypeResolution → UInt64
  | .original => 0
  | .any => 1
  | .int => 2

def encodePhysical : ParserProofs.ExternalPhysicalSignature.PhysicalKind → UInt64
  | .word => 0
  | .stringAggregate => 1
  | .outPointer => 2

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let valueList ← readValues context inputCount.toNat
  let values := valueList.toArray
  if inputCount.toNat < 8 then
    return (18446744073709551615 : UInt64)
  let parameterCount := (inputAt values 0).toNat
  if inputCount.toNat != 8 + 3 * parameterCount then
    return (18446744073709551615 : UInt64)
  let parameters := (List.range parameterCount).map fun index =>
    let base := 8 + index * 3
    ({ logicalStringAggregate := boolAt values base,
       isVararg := boolAt values (base + 1),
       abiKind := decodeABI (inputAt values (base + 2)) } : ParserProofs.ExternalPhysicalSignature.ParameterInput)
  let input : ParserProofs.ExternalPhysicalSignature.SignatureInput := {
    parameters := parameters,
    hasRuntimeSpec := boolAt values 1,
    abiParameterCountMatches := boolAt values 2,
    isRawNumericComparisonHelper := boolAt values 3,
    appendThrownChannel := boolAt values 4,
    returnConversionLogicalStringAggregate := boolAt values 5,
    returnFallbackLogicalStringAggregate := boolAt values 6,
    returnABIKind := decodeABI (inputAt values 7)
  }
  let physical := ParserProofs.ExternalPhysicalSignature.physicalParameters input
  let resolutions := parameters.map (ParserProofs.ExternalPhysicalSignature.resolveParameter input)
  writeAll context (
    [UInt64.ofNat physical.length,
     encodeResolution (ParserProofs.ExternalPhysicalSignature.resolveReturn input),
     encodePhysical (ParserProofs.ExternalPhysicalSignature.physicalReturn input)]
      ++ physical.map encodePhysical
      ++ resolutions.map encodeResolution
  )

@[export kswiftk_lean_externsig_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ExternalPhysicalSignatureFFI

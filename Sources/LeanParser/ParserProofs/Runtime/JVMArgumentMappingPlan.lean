/-
Byte-array JVM argument-mapping planning for the generated word binding.
-/
import ParserProofs.JVMArgumentMappingPlan

namespace ParserProofs.Runtime.JVMArgumentMappingPlan

def rowWidth : Nat := 27

structure ScanInput where
  bytes : ByteArray
  contextParameterCount : UInt64
  valueParameterCount : UInt64
  hasVararg : UInt64
  varargIndexPlusOne : UInt64
  argumentCount : UInt64

structure ScanResult where
  words : Array UInt64

def byteAt (bytes : List UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def wordAt (bytes : List UInt8) (index : Nat) : Nat := Id.run do
  let mut result := 0
  for byteIndex in [0:8] do
    result := result + byteAt bytes (index + byteIndex) * 2 ^ (byteIndex * 8)
  return result

def decodeArgument (bytes : List UInt8) (row : Nat) : ParserProofs.JVMArgumentMappingPlan.ArgumentInput :=
  let offset := row * rowWidth
  { hasContextMapping := byteAt bytes offset != 0
    contextIndex := wordAt bytes (offset + 1)
    hasParameterMapping := byteAt bytes (offset + 9) != 0
    parameterIndex := wordAt bytes (offset + 10)
    hasLabelParameter := byteAt bytes (offset + 18) != 0
    labelParameterIndex := wordAt bytes (offset + 19) }

def decodeArguments (bytes : List UInt8) (count row : Nat) : List ParserProofs.JVMArgumentMappingPlan.ArgumentInput :=
  if row >= count then [] else decodeArgument bytes row :: decodeArguments bytes count (row + 1)
termination_by count - row

def validFlags (bytes : List UInt8) (count row : Nat) : Bool :=
  if row >= count then true
  else
    let offset := row * rowWidth
    byteAt bytes offset <= 1 && byteAt bytes (offset + 9) <= 1 && byteAt bytes (offset + 18) <= 1
      && validFlags bytes count (row + 1)
termination_by count - row

def encodeDecision (decision : ParserProofs.JVMArgumentMappingPlan.Decision) : List UInt64 :=
  [UInt64.ofNat decision.action, UInt64.ofNat decision.index]

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let count := input.argumentCount.toNat
  let invalidVarargShape :=
    input.hasVararg > 1
      || (input.hasVararg == 1 && input.varargIndexPlusOne == 0)
      || (input.hasVararg == 0 && input.varargIndexPlusOne != 0)
  if bytes.length != count * rowWidth || !validFlags bytes count 0 || invalidVarargShape then
    ⟨#[]⟩
  else
    let configuration : ParserProofs.JVMArgumentMappingPlan.Configuration := {
      contextParameterCount := input.contextParameterCount.toNat
      valueParameterCount := input.valueParameterCount.toNat
      hasVararg := input.hasVararg == 1
      varargIndex := if input.varargIndexPlusOne == 0 then 0 else input.varargIndexPlusOne.toNat - 1
    }
    let plan := ParserProofs.JVMArgumentMappingPlan.plan configuration (decodeArguments bytes count 0)
    let words := UInt64.ofNat plan.length :: plan.flatMap encodeDecision
    ⟨words.toArray⟩

end ParserProofs.Runtime.JVMArgumentMappingPlan

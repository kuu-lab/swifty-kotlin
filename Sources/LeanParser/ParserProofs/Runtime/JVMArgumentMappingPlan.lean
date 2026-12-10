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

def byteAt (bytes : ByteArray) (index : Nat) : Nat :=
  (bytes.data.getD index 0).toNat

def wordAt (bytes : ByteArray) (index : Nat) : Nat := Id.run do
  let mut result := 0
  for byteIndex in [0:8] do
    result := result + byteAt bytes (index + byteIndex) * 2 ^ (byteIndex * 8)
  return result

def decodeArgument (bytes : ByteArray) (row : Nat) : ParserProofs.JVMArgumentMappingPlan.ArgumentInput :=
  let offset := row * rowWidth
  { hasContextMapping := byteAt bytes offset != 0
    contextIndex := wordAt bytes (offset + 1)
    hasParameterMapping := byteAt bytes (offset + 9) != 0
    parameterIndex := wordAt bytes (offset + 10)
    hasLabelParameter := byteAt bytes (offset + 18) != 0
    labelParameterIndex := wordAt bytes (offset + 19) }

def decodeArguments (bytes : ByteArray) (count : Nat) : List ParserProofs.JVMArgumentMappingPlan.ArgumentInput := Id.run do
  let mut reversed := []
  for row in [0:count] do
    reversed := decodeArgument bytes row :: reversed
  return reversed.reverse

def validFlags (bytes : ByteArray) (count : Nat) : Bool := Id.run do
  for row in [0:count] do
    let offset := row * rowWidth
    if byteAt bytes offset > 1 || byteAt bytes (offset + 9) > 1 || byteAt bytes (offset + 18) > 1 then
      return false
  return true

def encodeDecision (decision : ParserProofs.JVMArgumentMappingPlan.Decision) : List UInt64 :=
  [UInt64.ofNat decision.action, UInt64.ofNat decision.index]

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let count := input.argumentCount.toNat
  let invalidVarargShape :=
    input.hasVararg > 1
      || (input.hasVararg == 1 && input.varargIndexPlusOne == 0)
      || (input.hasVararg == 0 && input.varargIndexPlusOne != 0)
  if bytes.size != count * rowWidth || !validFlags bytes count || invalidVarargShape then
    ⟨#[]⟩
  else
    let configuration : ParserProofs.JVMArgumentMappingPlan.Configuration := {
      contextParameterCount := input.contextParameterCount.toNat
      valueParameterCount := input.valueParameterCount.toNat
      hasVararg := input.hasVararg == 1
      varargIndex := if input.varargIndexPlusOne == 0 then 0 else input.varargIndexPlusOne.toNat - 1
    }
    let plan := ParserProofs.JVMArgumentMappingPlan.plan configuration (decodeArguments bytes count)
    let words := UInt64.ofNat plan.length :: plan.flatMap encodeDecision
    ⟨words.toArray⟩

end ParserProofs.Runtime.JVMArgumentMappingPlan

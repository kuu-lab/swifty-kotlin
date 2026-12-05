/-
Byte-array annotation type-argument classification for the generated word binding.
-/
import ParserProofs.AnnotationTypeArgumentPlan

namespace ParserProofs.Runtime.AnnotationTypeArgumentPlan

def rowWidth : Nat := 20

structure ScanInput where
  bytes : ByteArray
  constructorKind : UInt64
  aliasParameterCount : UInt64
  nominalParameterCount : UInt64
  lessThanStart : UInt64
  lessThanEnd : UInt64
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

def decodeArgument (bytes : List UInt8) (row : Nat) : ParserProofs.AnnotationTypeArgumentPlan.ArgumentInput :=
  let offset := row * rowWidth
  { variance := byteAt bytes offset
    bodyState := byteAt bytes (offset + 1)
    singleStar := byteAt bytes (offset + 2) != 0
    hasRange := byteAt bytes (offset + 3) != 0
    rangeStart := wordAt bytes (offset + 4)
    rangeEnd := wordAt bytes (offset + 12) }

def decodeArguments (bytes : List UInt8) (count row : Nat) : List ParserProofs.AnnotationTypeArgumentPlan.ArgumentInput :=
  if row >= count then [] else decodeArgument bytes row :: decodeArguments bytes count (row + 1)
termination_by count - row

def encodeDecision (decision : ParserProofs.AnnotationTypeArgumentPlan.ArgumentDecision) : List UInt64 :=
  [UInt64.ofNat decision.action, UInt64.ofNat (if decision.hasRange then 1 else 0),
    UInt64.ofNat decision.rangeStart, UInt64.ofNat decision.rangeEnd]

def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  let count := input.argumentCount.toNat
  if bytes.length != count * rowWidth || input.constructorKind > 1 then
    ⟨#[]⟩
  else
    let plan := ParserProofs.AnnotationTypeArgumentPlan.plan {
      constructorKind := input.constructorKind.toNat
      aliasParameterCount := input.aliasParameterCount.toNat
      nominalParameterCount := input.nominalParameterCount.toNat
      lessThanStart := input.lessThanStart.toNat
      lessThanEnd := input.lessThanEnd.toNat
      arguments := decodeArguments bytes count 0
    }
    let header := [UInt64.ofNat plan.expectedCount,
      UInt64.ofNat (if plan.hasArityMismatch then 1 else 0),
      UInt64.ofNat plan.lessThanStart, UInt64.ofNat plan.lessThanEnd,
      UInt64.ofNat plan.arguments.length]
    let body := plan.arguments.flatMap encodeDecision
    ⟨(header ++ body).toArray⟩

end ParserProofs.Runtime.AnnotationTypeArgumentPlan

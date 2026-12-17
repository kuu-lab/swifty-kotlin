import ParserProofs.MethodDescriptor

namespace ParserProofs.Runtime.JVMMetadataAnnotationClassID

open ParserProofs.MethodDescriptor

structure ScanInput where
  bytes : ByteArray
  descriptorSize : Nat
  use : UInt8

structure ScanResult where
  status : UInt8
  dimensions : Nat
  name : Array UInt64
  deriving Repr, BEq

private def primitiveName : Primitive → String
  | .byte => "kotlin/Byte"
  | .short => "kotlin/Short"
  | .char => "kotlin/Char"
  | .int => "kotlin/Int"
  | .long => "kotlin/Long"
  | .float => "kotlin/Float"
  | .double => "kotlin/Double"
  | .boolean => "kotlin/Boolean"
  | .void => "kotlin/Unit"

private def componentName (descriptor markers : ByteArray) (start : Nat) : Option ByteArray := do
  let marker ← markers[start]?
  if start + 1 == markers.size then
    return (primitiveName (← primitive marker)).toUTF8
  if marker != 76 || markers[markers.size - 1]? != some 59 then failure
  let internalName := descriptor.extract (start + 1) (descriptor.size - 1)
  if internalName.data == "java/lang/String".toUTF8.data then
    return "kotlin/String".toUTF8
  let mut name := ByteArray.empty
  for i in [start + 1:descriptor.size - 1] do
    name := name.push (if markers[i]? == some 36 then 46 else descriptor[i]!)
  return name

private def arrayStatus (use : UInt8) (dimensions : Nat) : UInt8 :=
  if dimensions == 0 then 0
  else if use == 0 then 2
  else if use == 1 then 3
  else 0

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let size := input.descriptorSize
  if input.use > 2 || (input.bytes.size != size && input.bytes.size != size * 2) then
    return ⟨4, 0, #[]⟩
  let descriptor := input.bytes.extract 0 size
  let markers := if input.bytes.size == size then descriptor else input.bytes.extract size (size * 2)
  let dimensions := arrayComponentStart markers 0 size
  let some name := componentName descriptor markers dimensions | return ⟨1, 0, #[]⟩
  let status := arrayStatus input.use dimensions
  if status != 0 then return ⟨status, 0, #[]⟩
  return ⟨0, dimensions, name.data.map UInt8.toUInt64⟩

theorem arrayStatus_zero_dimensions (use : UInt8) :
    arrayStatus use 0 = 0 := rfl

theorem arrayStatus_positive_dimensions (dimensions : Nat) (hPos : dimensions ≠ 0) :
    arrayStatus 0 dimensions = 2 ∧
    arrayStatus 1 dimensions = 3 ∧
    ∀ use : UInt8, use ≠ 0 → use ≠ 1 → arrayStatus use dimensions = 0 := by
  refine ⟨?_, ?_, ?_⟩
  · simp [arrayStatus, hPos]
  · simp [arrayStatus, hPos]
  · intro use h0 h1
    simp [arrayStatus, hPos, h0, h1]

theorem run_rejects_invalid_use (input : ScanInput) (hUse : input.use > 2) :
    run input = ⟨4, 0, #[]⟩ := by
  unfold run
  simp [hUse]

theorem run_rejects_invalid_size (input : ScanInput)
    (hNe1 : input.bytes.size ≠ input.descriptorSize)
    (hNe2 : input.bytes.size ≠ input.descriptorSize * 2) :
    run input = ⟨4, 0, #[]⟩ := by
  unfold run
  simp [hNe1, hNe2]

theorem primitiveName_nonempty (p : Primitive) :
    (primitiveName p).isEmpty = false := by
  cases p <;> rfl

end ParserProofs.Runtime.JVMMetadataAnnotationClassID

import ParserProofs.MethodDescriptor

namespace ParserProofs.JVMLoweredConstructor

def visibility (flags : UInt32) : Option Bool :=
  match (flags >>> 1) &&& 7 with
  | 2 => some true
  | 3 => some false
  | _ => none

def hasDefault (flags : UInt8) : Bool := flags &&& 2 != 0

private def markerSuffix := "Lkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8

structure Plan where
  descriptorPrefix : Nat
  stripMarker : Bool
  defaults : Array UInt8
  deriving Repr

def plan (descriptor parameterFlags : ByteArray) (resolvedParameterCount : Nat) : Option Plan := do
  if parameterFlags.isEmpty || resolvedParameterCount != parameterFlags.size then none else
    let stripMarker := descriptor.size ≥ markerSuffix.size &&
      (descriptor.extract (descriptor.size - markerSuffix.size) descriptor.size).data == markerSuffix.data
    let defaults := parameterFlags.data.map fun flags => if hasDefault flags then 1 else 0
    let ends := MethodDescriptor.ends descriptor
    if ends.size != parameterFlags.size + (if stripMarker then 2 else 1) ||
        descriptor[descriptor.size - 1]? != some 86 ||
        !(stripMarker || defaults.contains 1) then none else
      some ⟨descriptor.size - (if stripMarker then markerSuffix.size else 0), stripMarker, defaults⟩

theorem accepted_preserves_parameter_positions {descriptor flags : ByteArray} {count : Nat}
    {result : Plan} (h : plan descriptor flags count = some result) :
    result.defaults.size = flags.size := by
  unfold plan at h
  split at h
  · contradiction
  · dsimp at h
    split at h <;> split at h <;> cases h <;> simp only [Array.size_map, ByteArray.size]

example : visibility 4 = some true := by decide
example : visibility 6 = some false := by decide
example : visibility 8 = none := by decide
example : (plan "(IJ)V".toUTF8 ⟨#[0, 2]⟩ 2).map (·.defaults) = some #[0, 1] := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[0]⟩ 1).isNone := by decide +kernel
example : (plan "(I)I".toUTF8 ⟨#[2]⟩ 1).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2, 0]⟩ 2).isNone := by decide +kernel
example : (plan "(I)V".toUTF8 ⟨#[2]⟩ 0).isNone := by decide +kernel
example : (plan "(ILkotlin/jvm/internal/DefaultConstructorMarker;)V".toUTF8 ⟨#[0]⟩ 1).map
    (fun result => (result.descriptorPrefix, result.defaults)) = some (2, #[0]) := by decide +kernel

end ParserProofs.JVMLoweredConstructor

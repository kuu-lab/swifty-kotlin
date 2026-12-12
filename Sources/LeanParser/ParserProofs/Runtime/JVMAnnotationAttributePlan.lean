namespace ParserProofs.Runtime.JVMAnnotationAttributePlan

structure Input where
  annotations : Array UInt64
  hasMetadata : UInt64

structure Result where
  visibleCount : UInt64
  invisibleCount : UInt64
  entries : Array UInt64

private def overflow : UInt64 := 0xffffffffffffffff

private def attributeCount (count : Nat) : UInt64 :=
  if count ≤ 65535 then count.toUInt64 else overflow

private def annotationEntry (offset parameterIndex : Nat) : UInt64 :=
  if parameterIndex ≤ 255 then offset.toUInt64 else overflow

private theorem countOverflow (count : Nat) (h : 65535 < count) :
    attributeCount count = overflow := by
  simp [attributeCount, Nat.not_le.mpr h]

private theorem indexOverflow (offset parameterIndex : Nat) (h : 255 < parameterIndex) :
    annotationEntry offset parameterIndex = overflow := by
  simp [annotationEntry, Nat.not_le.mpr h]

/- Input words store visibility in bit 0 and the type parameter index in the remaining bits.
   Output entries are visible first, then invisible. A count of overflow has no entries.
   Entry tags overflow and overflow - 1 represent an invalid parameter index and metadata. -/
-- @describe word
def run (input : Input) : Result := Id.run do
  let mut visible : Array UInt64 := if input.hasMetadata == 0 then #[] else #[overflow - 1]
  let mut invisible : Array UInt64 := #[]
  for offset in [:input.annotations.size] do
    let word := input.annotations.getD offset 0
    let entry := annotationEntry offset (word >>> 1).toNat
    if word &&& 1 == 1 then
      visible := visible.push entry
    else
      invisible := invisible.push entry
  let visibleCount := attributeCount visible.size
  let invisibleCount := attributeCount invisible.size
  let visibleEntries := if visibleCount == overflow then #[] else visible
  let invisibleEntries := if invisibleCount == overflow then #[] else invisible
  return ⟨visibleCount, invisibleCount, visibleEntries ++ invisibleEntries⟩

end ParserProofs.Runtime.JVMAnnotationAttributePlan

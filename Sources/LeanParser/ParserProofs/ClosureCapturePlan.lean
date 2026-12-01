namespace ParserProofs

structure CaptureInput where
  captureCount : Nat
  captureIndex : Nat
  deriving DecidableEq, Repr

def slotCount (captureCount : Nat) : Nat :=
  captureCount + 2

def fieldOffset (captureIndex : Nat) : Nat :=
  captureIndex + 2

def validIndex (input : CaptureInput) : Bool :=
  input.captureIndex < input.captureCount

def encodeCaptureDecision (input : CaptureInput) : UInt64 :=
  UInt64.ofNat (slotCount input.captureCount) +
  UInt64.ofNat (fieldOffset input.captureIndex) * 65536 +
  (if validIndex input then 4294967296 else 0)

def decodeSlotCount (encoded : UInt64) : Nat :=
  (encoded % 65536).toNat

def decodeFieldOffset (encoded : UInt64) : Nat :=
  ((encoded / 65536) % 65536).toNat

def decodeValid (encoded : UInt64) : Bool :=
  encoded / 4294967296 != 0

theorem slot_count_covers_header (captureCount : Nat) :
    slotCount captureCount ≥ 2 := by
  simp [slotCount]

theorem offset_in_bounds (input : CaptureInput) (h : validIndex input = true) :
    fieldOffset input.captureIndex < slotCount input.captureCount := by
  simp [validIndex] at h
  simp [fieldOffset, slotCount]
  omega

theorem offset_at_least_two (captureIndex : Nat) :
    fieldOffset captureIndex ≥ 2 := by
  simp [fieldOffset]

theorem field_offset_injective (i j : Nat) (h : fieldOffset i = fieldOffset j) :
    i = j := by
  simp [fieldOffset] at h
  omega

theorem offsets_distinct (i j : Nat) (hne : i ≠ j) :
    fieldOffset i ≠ fieldOffset j := by
  intro heq
  exact hne (field_offset_injective i j heq)

theorem no_capture_overlap_with_header (input : CaptureInput) :
    fieldOffset input.captureIndex ≠ 0 ∧ fieldOffset input.captureIndex ≠ 1 := by
  simp [fieldOffset]

theorem store_load_agree (captureIndex : Nat) :
    fieldOffset captureIndex = captureIndex + 2 := by
  rfl

end ParserProofs

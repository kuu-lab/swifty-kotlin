import Std

namespace ParserProofs.JVMAnnotationValue

structure ByteInput where
  size : Nat
  byteAt : Nat → UInt8

def bigEndian (input : ByteInput) (pos : Nat) : Nat → Nat
  | 0 => 0
  | width + 1 => bigEndian input pos width * 256 + (input.byteAt (pos + width)).toNat

def readWord (input : ByteInput) (pos width : Nat) : Option Nat :=
  if pos + width ≤ input.size then some (bigEndian input pos width) else none

def signed (width bits : Nat) : Int :=
  if bits < 2 ^ (width - 1) then (bits : Int) else (bits : Int) - 2 ^ width

inductive Kind where
  | integral (tag : UInt8)
  | constant | boolean | string | classType | enumEntry | annotation | array
  deriving DecidableEq

def kindForTag : UInt8 → Option Kind
  | 66 => some (.integral 66)
  | 67 => some (.integral 67)
  | 83 => some (.integral 83)
  | 68 | 70 | 73 | 74 => some .constant
  | 90 => some .boolean
  | 115 => some .string
  | 99 => some .classType
  | 101 => some .enumEntry
  | 64 => some .annotation
  | 91 => some .array
  | _ => none

def Kind.code : Kind → UInt8
  | .integral tag => tag
  | .constant => 1
  | .boolean => 90
  | .string => 115
  | .classType => 99
  | .enumEntry => 101
  | .annotation => 64
  | .array => 91

structure Entry where
  kind : Kind
  first : Nat
  second : Nat
  name : Nat
  deriving DecidableEq

structure ScanResult where
  endOffset : Nat
  entries : Array Entry
  deriving DecidableEq

def payload (input : ByteInput) (pos : Nat) (kind : Kind) : Option (Nat × Nat × Nat) := do
  let first ← readWord input pos 2
  match kind with
  | .enumEntry | .annotation =>
    let second ← readWord input (pos + 2) 2
    pure (pos + 4, first, second)
  | _ => pure (pos + 2, first, 0)

def scanValue (input : ByteInput) (skip : Bool) :
    (fuel pos name : Nat) → Array Entry → Option ScanResult
  | 0, _, _, _ => none
  | fuel + 1, pos, name, entries => do
    if pos ≥ input.size then none else
      let kind ← kindForTag (input.byteAt pos)
      let (next, first, second) ← payload input (pos + 1) kind
      let entries := if skip then entries else entries.push ⟨kind, first, second, name⟩
      let mut result : ScanResult := ⟨next, entries⟩
      match kind with
      | .annotation =>
        -- The decoding path historically checks depth on entering the annotation body,
        -- even when it has no pairs. The skip path only checks on entering a value.
        if !skip && fuel == 0 then return ← none
        for _ in [:second] do
          let name ← readWord input result.endOffset 2
          result ← scanValue input skip fuel (result.endOffset + 2) name result.entries
      | .array =>
        for _ in [:first] do
          result ← scanValue input skip fuel result.endOffset 0 result.entries
      | _ => pure ()
      return result

def scan (input : ByteInput) (skip : Bool) : Option ScanResult :=
  scanValue input skip 64 0 0 #[]

theorem word_big_endian_u2 (input : ByteInput) (pos : Nat) :
    bigEndian input pos 2 = (input.byteAt pos).toNat * 256 + (input.byteAt (pos + 1)).toNat := by
  simp [bigEndian]

theorem word_big_endian_append (input : ByteInput) (pos width : Nat) :
    bigEndian input pos (width + 1) =
      bigEndian input pos width * 256 + (input.byteAt (pos + width)).toNat := rfl

theorem bigEndian_lt (input : ByteInput) (pos width : Nat) :
    bigEndian input pos width < 256 ^ width := by
  induction width with
  | zero => simp [bigEndian]
  | succ width ih =>
    have byteBound := UInt8.toNat_lt (input.byteAt (pos + width))
    simp only [bigEndian, Nat.pow_succ]
    omega

set_option maxRecDepth 4096 in
theorem signed_constant_i32 (input : ByteInput) (pos : Nat) :
    signed 32 (bigEndian input pos 4) =
      (bigEndian input pos 4 : Int) - (if (input.byteAt pos).toNat < 128 then 0 else 2 ^ 32) := by
  have h1 := UInt8.toNat_lt (input.byteAt (pos + 1))
  have h2 := UInt8.toNat_lt (input.byteAt (pos + 2))
  have h3 := UInt8.toNat_lt (input.byteAt (pos + 3))
  unfold signed
  simp only [bigEndian, Nat.add_zero, Nat.zero_mul, Nat.zero_add]
  split <;> split <;> first | rfl | (simp only [Nat.reducePow] at *; omega)

set_option maxRecDepth 4096 in
theorem signed_constant_i64 (input : ByteInput) (pos : Nat) :
    signed 64 (bigEndian input pos 8) =
      (bigEndian input pos 8 : Int) - (if (input.byteAt pos).toNat < 128 then 0 else 2 ^ 64) := by
  have h1 := UInt8.toNat_lt (input.byteAt (pos + 1))
  have h2 := UInt8.toNat_lt (input.byteAt (pos + 2))
  have h3 := UInt8.toNat_lt (input.byteAt (pos + 3))
  have h4 := UInt8.toNat_lt (input.byteAt (pos + 4))
  have h5 := UInt8.toNat_lt (input.byteAt (pos + 5))
  have h6 := UInt8.toNat_lt (input.byteAt (pos + 6))
  have h7 := UInt8.toNat_lt (input.byteAt (pos + 7))
  unfold signed
  simp only [bigEndian, Nat.add_zero, Nat.zero_mul, Nat.zero_add]
  split <;> split <;> first | rfl | (simp only [Nat.reducePow] at *; omega)

theorem one_index_shape (input : ByteInput) (pos : Nat) (kind : Kind)
    (h₁ : kind ≠ .enumEntry) (h₂ : kind ≠ .annotation) :
    payload input pos kind = (readWord input pos 2).map (fun first => (pos + 2, first, 0)) := by
  cases kind <;> simp_all [payload, Option.map, Option.bind_eq_bind, bind, pure] <;>
    cases readWord input pos 2 <;> rfl

theorem enum_shape (input : ByteInput) (pos : Nat) :
    payload input pos .enumEntry = (do
      let type ← readWord input pos 2
      let name ← readWord input (pos + 2) 2
      pure (pos + 4, type, name)) := rfl

theorem annotation_shape (input : ByteInput) (pos : Nat) :
    payload input pos .annotation = (do
      let descriptor ← readWord input pos 2
      let count ← readWord input (pos + 2) 2
      pure (pos + 4, descriptor, count)) := rfl

theorem depth_exhausted (input : ByteInput) (skip : Bool) (pos name : Nat) (entries : Array Entry) :
    scanValue input skip 0 pos name entries = none := rfl

theorem annotation_requires_child_depth (input : ByteInput) (pos name : Nat)
    (entries : Array Entry) (inBounds : pos < input.size) (tag : input.byteAt pos = 64) :
    scanValue input false 1 pos name entries = none := by
  rw [scanValue]
  simp only [Nat.not_le_of_lt inBounds, ↓reduceIte, tag, kindForTag, Option.bind_eq_bind, bind]
  cases h : payload input (pos + 1) .annotation <;> simp [Option.bind, h]

theorem truncated_word (input : ByteInput) (pos width : Nat) (h : input.size < pos + width) :
    readWord input pos width = none := by simp [readWord, Nat.not_le.mpr h]

theorem missing_tag (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (h : input.size ≤ pos) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel <;> simp [scanValue, h]

theorem invalid_tag (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (h : kindForTag (input.byteAt pos) = none) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    rw [scanValue]
    split <;> simp [h, Option.bind_eq_bind, bind]

theorem truncated_payload (input : ByteInput) (skip : Bool) (fuel pos name : Nat)
    (entries : Array Entry) (kind : Kind)
    (tag : kindForTag (input.byteAt pos) = some kind)
    (truncated : payload input (pos + 1) kind = none) :
    scanValue input skip fuel pos name entries = none := by
  cases fuel with
  | zero => rfl
  | succ fuel =>
    rw [scanValue]
    split <;> simp [tag, truncated, Option.bind_eq_bind, bind]

private def fixture (bytes : Array UInt8) : ByteInput :=
  ⟨bytes.size, fun index => bytes[index]!⟩

private def nest (header : Array UInt8) (depth : Nat) (leaf : Array UInt8) : Array UInt8 :=
  (List.replicate depth header).foldr (· ++ ·) leaf

example : (scan (fixture (nest #[91, 0, 1] 63 #[91, 0, 0])) false).isSome = true := by native_decide
example : scan (fixture (nest #[91, 0, 1] 64 #[91, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) true =
    some ⟨194, #[]⟩ := by native_decide
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0, 3]) false =
    some ⟨16, #[⟨.annotation, 1, 1, 0⟩, ⟨.array, 2, 0, 2⟩,
      ⟨.constant, 258, 0, 0⟩, ⟨.string, 3, 0, 0⟩]⟩ := by native_decide
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0]) true =
    none := by native_decide

end ParserProofs.JVMAnnotationValue

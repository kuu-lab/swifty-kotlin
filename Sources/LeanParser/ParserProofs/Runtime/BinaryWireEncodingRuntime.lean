import ParserProofs.BinaryWireEncoding
import ParserProofs.KlibBinary

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section

/- Original module: LEB128SignedToUnsigned. -/


section
/-
Record-shaped signed LEB128 encoding for the generated word binding.
-/

namespace ParserProofs.Runtime.LEB128Signed

structure Input where
  bits : UInt64

structure Result where
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64
  b4 : UInt64
  b5 : UInt64
  b6 : UInt64
  b7 : UInt64
  b8 : UInt64
  b9 : UInt64
  count : UInt64

private def byteAt (bytes : List Nat) (index : Nat) : UInt64 :=
  UInt64.ofNat (bytes.getD index 0)

-- @describe word ParserProofs.Runtime.LEB128Signed.run
def run (input : Input) : Result :=
  let bytes := ParserProofs.LEB128.encodeSigned input.bits.toInt64.toInt
  ⟨byteAt bytes 0, byteAt bytes 1, byteAt bytes 2, byteAt bytes 3, byteAt bytes 4,
   byteAt bytes 5, byteAt bytes 6, byteAt bytes 7, byteAt bytes 8, byteAt bytes 9,
   UInt64.ofNat bytes.length⟩

end ParserProofs.Runtime.LEB128Signed
end

section
/-
Record-shaped unsigned LEB128 encoding for the generated word binding.
-/

namespace ParserProofs.Runtime.LEB128Unsigned

structure Input where
  value : UInt64

structure Result where
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64
  b4 : UInt64
  b5 : UInt64
  b6 : UInt64
  b7 : UInt64
  b8 : UInt64
  b9 : UInt64
  count : UInt64

private def byteAt (bytes : List Nat) (index : Nat) : UInt64 :=
  UInt64.ofNat (bytes.getD index 0)

-- @describe word ParserProofs.Runtime.LEB128Unsigned.run
def run (input : Input) : Result :=
  let bytes := ParserProofs.LEB128.encodeUnsigned input.value.toNat
  ⟨byteAt bytes 0, byteAt bytes 1, byteAt bytes 2, byteAt bytes 3, byteAt bytes 4,
   byteAt bytes 5, byteAt bytes 6, byteAt bytes 7, byteAt bytes 8, byteAt bytes 9,
   UInt64.ofNat bytes.length⟩

end ParserProofs.Runtime.LEB128Unsigned
end

end

section

/- Original module: ProtoFixed64. -/

namespace ParserProofs.Runtime.ProtoFixed64

structure ScanInput where
  bytes : ByteArray
  offset : UInt64

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt64

-- @describe word ParserProofs.Runtime.ProtoFixed64.run
def run (input : ScanInput) : ScanResult :=
  let offset := input.offset.toNat
  match ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) offset with
  | .ok (value, next) => ⟨0, UInt64.ofNat (next - offset), UInt64.ofNat value⟩
  | .error .truncated => ⟨1, 0, 0⟩
  | .error .offsetOutOfRange => ⟨2, 0, 0⟩

theorem run_success (input : ScanInput) (value next : Nat)
    (decoded : ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) input.offset.toNat = .ok (value, next)) :
    (run input).outcome = 0 ∧ (run input).consumed = 8 ∧ (run input).value.toNat = value := by
  obtain ⟨valueEq, nextEq, _⟩ := ProtoFixed64.decode_success _ _ _ _ _ decoded
  have fits : value < 2 ^ 64 := by
    rw [valueEq]
    exact ProtoFixed64.littleEndian_fits_uint64 _ _ (fun index => UInt8.toNat_lt _)
  have consumed : next - input.offset.toNat = 8 := by omega
  simp [run, decoded, consumed, Nat.mod_eq_of_lt fits]

theorem run_failure_does_not_consume (input : ScanInput) (error : ProtoFixed64.ReadError)
    (decoded : ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) input.offset.toNat = .error error) :
    (run input).consumed = 0 := by
  cases error <;> simp [run, decoded]

end ParserProofs.Runtime.ProtoFixed64

end

section

/- Original module: ProtoLengthToRuntime. -/


section
namespace ParserProofs.Runtime.ProtoLengthDelimited

structure ScanInput where
  bytes : ByteArray
  available : UInt64

structure ScanResult where
  outcome : UInt8
  payloadStart : UInt64
  payloadLength : UInt64

-- @describe word ParserProofs.Runtime.ProtoLengthDelimited.run
def run (input : ScanInput) : ScanResult :=
  let available := input.available.toNat
  if input.bytes.size != min 10 available then ⟨255, 0, 0⟩
  else match ProtoFields.readLengthDelimited ⟨available, fun index => (input.bytes.get! index).toNat⟩ 0 with
  | .ok parsed => ⟨0, UInt64.ofNat parsed.payloadStart, UInt64.ofNat parsed.payloadLength⟩
  | .error .truncatedVarint => ⟨1, 0, 0⟩
  | .error .overflowVarint => ⟨2, 0, 0⟩
  | .error .lengthTooLarge => ⟨3, 0, 0⟩
  | .error .truncatedLength => ⟨4, 0, 0⟩
  | .error _ => ⟨255, 0, 0⟩

end ParserProofs.Runtime.ProtoLengthDelimited
end

section
namespace ParserProofs.Runtime.ProtoFixed32

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  success : Bool
  consumed : UInt8
  value : UInt32

private def asFieldInput (bytes : ByteArray) : ProtoFields.Input :=
  ⟨bytes.size, fun index => (bytes.get! index).toNat⟩

-- @describe word ParserProofs.Runtime.ProtoFixed32.run
def run (input : ScanInput) : ScanResult :=
  match ProtoFields.parseValue (asFieldInput input.bytes) (afterTag := 0) (field := 0) (wire := 5) with
  | .ok field => ⟨true, UInt8.ofNat field.entryEnd, UInt32.ofNat field.value⟩
  | .error _ => ⟨false, 0, 0⟩

def littleEndian32 (read : Nat → Nat) (position : Nat) : Nat :=
  let digit := fun index => read (position + index) * 256 ^ index
  digit 0 + digit 1 + digit 2 + digit 3

private theorem foldFour (digit : Nat → Nat) :
    (List.range 4).foldl (fun value index => value + digit index) 0 =
      digit 0 + digit 1 + digit 2 + digit 3 := by
  rw [show List.range 4 = [0, 1, 2, 3] by decide]
  simp only [List.foldl_cons, List.foldl_nil, Nat.zero_add]

theorem parse_fixed32 (input : ProtoFields.Input) (position field : Nat) :
    ProtoFields.parseValue input position field 5 =
      if position + 4 ≤ input.count then
        .ok ⟨littleEndian32 input.read position, position, 4, position + 4⟩
      else .error .truncatedFixed32 := by
  simp only [ProtoFields.parseValue, show (5 : Nat) ≠ 0 by decide,
    show (5 : Nat) ≠ 1 by decide, show (5 : Nat) ≠ 2 by decide, ite_false, ite_true]
  split
  · let parsed (value : Nat) : Except ProtoFields.ScanError ProtoFields.ParsedValue :=
      .ok ⟨value, position, 4, position + 4⟩
    exact congrArg parsed
      (foldFour (fun index => input.read (position + index) * 256 ^ index))
  · rfl

theorem run_success (input : ScanInput) (fits : 4 ≤ input.bytes.size) :
    (run input).success = true ∧ (run input).consumed = 4 ∧
      (run input).value.toNat =
        littleEndian32 (fun index => (input.bytes.get! index).toNat) 0 := by
  have b0 := UInt8.toNat_lt (input.bytes.get! 0)
  have b1 := UInt8.toNat_lt (input.bytes.get! 1)
  have b2 := UInt8.toNat_lt (input.bytes.get! 2)
  have b3 := UInt8.toNat_lt (input.bytes.get! 3)
  have valueBound : littleEndian32 (asFieldInput input.bytes).read 0 < 2 ^ 32 := by
    simp [littleEndian32, asFieldInput]
    omega
  rw [run, parse_fixed32, ite_eq_left (show 0 + 4 ≤ (asFieldInput input.bytes).count from fits)]
  exact ⟨rfl, rfl, UInt32.toNat_ofNat_of_lt' valueBound⟩

theorem run_truncated (input : ScanInput) (short : input.bytes.size < 4) :
    run input = ⟨false, 0, 0⟩ := by
  rw [run, parse_fixed32, ite_eq_right (show ¬ 0 + 4 ≤ (asFieldInput input.bytes).count
    from Nat.not_le.mpr short)]

end ParserProofs.Runtime.ProtoFixed32

/-
Record-shaped protobuf field scan for the generated scan binding.
The trailing output array reproduces the legacy encoding:
[0, entryCount, (field, wire, value, payloadStart, payloadLength)...] on success,
or [errorCode, a, b] on failure.
-/

namespace ParserProofs.Runtime.ProtoFields

open ParserProofs.ProtoFields

structure Input where
  bytes : ByteArray

structure Result where
  words : Array UInt64

private def entryWords (entry : Entry) : List UInt64 :=
  [UInt64.ofNat entry.field, UInt64.ofNat entry.wire, UInt64.ofNat entry.value,
    UInt64.ofNat entry.payloadStart, UInt64.ofNat entry.payloadLength]

private def errorWords : ScanError → List UInt64
  | .invalidTag tag => [1, UInt64.ofNat tag, 0]
  | .unsupportedWire wire field => [2, UInt64.ofNat wire, UInt64.ofNat field]
  | .truncatedVarint => [3, 0, 0]
  | .overflowVarint => [4, 0, 0]
  | .lengthTooLarge => [5, 0, 0]
  | .truncatedLength => [6, 0, 0]
  | .truncatedFixed32 => [7, 0, 0]
  | .truncatedFixed64 => [8, 0, 0]
  | .scanLimit => [9, 0, 0]

-- @describe word ParserProofs.Runtime.ProtoFields.run
def run (input : Input) : Result :=
  let bytes := input.bytes.data.toList
  match scan ⟨bytes.length, fun index => (bytes.getD index 0).toNat⟩ with
  | .ok (entries, _) =>
    ⟨([0, UInt64.ofNat entries.length] ++ entries.flatMap entryWords).toArray⟩
  | .error error =>
    ⟨(errorWords error).toArray⟩

end ParserProofs.Runtime.ProtoFields

/-
Record-shaped protobuf varint decode for the generated scan binding.
-/

namespace ParserProofs.Runtime.ProtoVarint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt64

-- @describe word ParserProofs.Runtime.ProtoVarint.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  let result := ProtoVarint.decode ⟨bytes.size, fun index => (bytes.get! index).toNat⟩
  match result with
  | .success value next => ⟨0, UInt64.ofNat next, UInt64.ofNat value⟩
  | .truncated next => ⟨1, UInt64.ofNat next, 0⟩
  | .overflow next => ⟨2, UInt64.ofNat next, 0⟩

end ParserProofs.Runtime.ProtoVarint
end

end

section
/-
Record-shaped KLIB binary lattice and coordinate decoding for the generated word binding.
-/

namespace ParserProofs.Runtime.KlibBinaryEncoding

structure Input where
  code : UInt64
  usesZigZag : UInt8

structure Result where
  first : UInt64
  second : UInt64
  start : UInt64
  finish : UInt64
  projectionIsStar : UInt64
  projectionOrdinal : UInt64
  projectionTypeIndex : UInt64

-- @describe word ParserProofs.Runtime.KlibBinaryEncoding.run
def run (input : Input) : Result :=
  let decoded := ParserProofs.KlibBinaryEncoding.decodeLattice input.code
  let coordinates := ParserProofs.KlibBinaryEncoding.decodeCoordinates input.code (input.usesZigZag != 0)
  let projection := ParserProofs.KlibBinaryEncoding.decodeTypeProjection input.code
  ⟨decoded.first.toUInt64, decoded.second.toUInt64, coordinates.start.toUInt64, coordinates.finish.toUInt64,
    if projection.isStar then 1 else 0, projection.varianceOrdinal.toUInt64, projection.typeIndex.toUInt64⟩

end ParserProofs.Runtime.KlibBinaryEncoding

/-
Record-shaped DEFLATE dynamic code-length expansion for the generated fixed-input
word binding. Output mirrors the hand-written layout exactly:
[0, appendedCount, appended...] on success or the error wire encoding.
-/

namespace ParserProofs.Runtime.KlibDynamicCodeLengths

open ParserProofs.KlibDynamicCodeLengths

structure Input where
  target : UInt64
  position : UInt64
  previous : UInt64
  symbol : UInt64
  extra : UInt64

structure Result where
  output : Array UInt64

private def errorWire : DclError → List UInt64
  | .repeatWithNoPreviousLength => [1]
  | .repeatOverflow => [2]
  | .zeroOverflow => [3]
  | .invalidSymbol symbol => [4, UInt64.ofNat symbol]

-- @describe word ParserProofs.Runtime.KlibDynamicCodeLengths.run
def run (input : Input) : Result :=
  match dclExpand input.target.toNat input.position.toNat input.previous.toNat input.symbol.toNat input.extra.toNat with
  | .success appended =>
    ⟨([0, UInt64.ofNat appended.length] ++ appended.map UInt64.ofNat).toArray⟩
  | .error error =>
    ⟨(errorWire error).toArray⟩

end ParserProofs.Runtime.KlibDynamicCodeLengths

/-
Record-shaped DEFLATE overlap-copy plan for the generated scan binding.
Input words are the output window bytes with length/distance/outputLimit as
fixed parameters. Output mirrors the hand-written layout exactly:
[0, appendedCount, appended...] on success, [errorCode] on failure,
empty array when the input words are not byte-sized.
-/

namespace ParserProofs.Runtime.KlibOverlapCopy

open ParserProofs.KlibOverlapCopy

structure Input where
  words : Array UInt64
  length : UInt64
  distance : UInt64
  outputLimit : UInt64

structure Result where
  output : Array UInt64

private def errorCode : OcError → UInt64
  | .distanceExceedsOutput => 1
  | .outputLimit => 2

-- @describe word ParserProofs.Runtime.KlibOverlapCopy.run
def run (input : Input) : Result :=
  if input.words.any (·.toNat > 255) then ⟨#[]⟩ else
  let bytes := input.words.map (·.toNat)
  match ocPlan input.length.toNat input.distance.toNat input.outputLimit.toNat bytes with
  | .success appended =>
    ⟨([0, UInt64.ofNat appended.size] ++ appended.toList.map UInt64.ofNat).toArray⟩
  | .error error =>
    ⟨#[errorCode error]⟩

end ParserProofs.Runtime.KlibOverlapCopy

/-
Record-shaped DEFLATE stored-block plan for the generated fixed word binding.
Input is the exact eight-word layout of the hand-written binding; output is a
status word (0 success / 1 truncated / 2 len mismatch / 3 output limit /
4 malformed input) with the five plan fields fixed.
-/

namespace ParserProofs.Runtime.KlibStoredBlock

open ParserProofs.KlibStoredBlock

structure InputRow where
  bitCount : UInt64
  index : UInt64
  inputCount : UInt64
  outputRemaining : UInt64
  lenLo : UInt64
  lenHi : UInt64
  nlenLo : UInt64
  nlenHi : UInt64

structure Result where
  status : UInt64
  alignedPosition : UInt64
  length : UInt64
  copyStart : UInt64
  copyEnd : UInt64
  nextPosition : UInt64

private def byteInWord (word : UInt64) : Option Nat :=
  if word.toNat < 256 then some word.toNat else none

-- @describe word ParserProofs.Runtime.KlibStoredBlock.run
def run (input : InputRow) : Result :=
  if input.index.toNat > input.inputCount.toNat then ⟨4, 0, 0, 0, 0, 0⟩ else
  match byteInWord input.lenLo, byteInWord input.lenHi, byteInWord input.nlenLo, byteInWord input.nlenHi with
  | some lenLo, some lenHi, some nlenLo, some nlenHi =>
    let planInput : Input := {
      bitCount := input.bitCount.toNat
      index := input.index.toNat
      inputCount := input.inputCount.toNat
      outputRemaining := input.outputRemaining.toNat
      lenLo := lenLo
      lenHi := lenHi
      nlenLo := nlenLo
      nlenHi := nlenHi
    }
    match plan planInput with
    | .ok result =>
      ⟨0, UInt64.ofNat result.alignedPosition, UInt64.ofNat result.length,
        UInt64.ofNat result.copyStart, UInt64.ofNat result.copyEnd, UInt64.ofNat result.nextPosition⟩
    | .error .truncatedInput => ⟨1, 0, 0, 0, 0, 0⟩
    | .error .lenMismatch => ⟨2, 0, 0, 0, 0, 0⟩
    | .error .outputLimit => ⟨3, 0, 0, 0, 0, 0⟩
  | _, _, _, _ => ⟨4, 0, 0, 0, 0, 0⟩

end ParserProofs.Runtime.KlibStoredBlock

namespace ParserProofs.Runtime.KlibUVarint

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt32

-- @describe word ParserProofs.Runtime.KlibUVarint.run
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes
  match ProtoVarint.decodeUInt32 ⟨bytes.size, fun index => (bytes.get! index).toNat⟩ with
  | .success value next => ⟨0, UInt64.ofNat next, UInt32.ofNat value⟩
  | .truncated next => ⟨1, UInt64.ofNat next, 0⟩
  | .overflow next => ⟨2, UInt64.ofNat next, 0⟩

end ParserProofs.Runtime.KlibUVarint

/-
Record-shaped wobbly UTF-8 decode for the generated scan binding.
Output units are flattened into the trailing array; status 0 = ok, otherwise
the error code (1 invalidLeadingByte, 2 truncated, 3 invalidContinuationByte,
4 invalidCodePoint).
-/

namespace ParserProofs.Runtime.KlibWobblyTF8

open ParserProofs.KlibWobblyTF8

structure Input where
  bytes : Array UInt64

structure Result where
  status : UInt64
  units : Array UInt64

private def errorCodeOf : DecodeError → UInt64
  | .invalidLeadingByte => 1
  | .truncated => 2
  | .invalidContinuationByte => 3
  | .invalidCodePoint => 4

-- @describe word ParserProofs.Runtime.KlibWobblyTF8.run
def run (input : Input) : Result :=
  match decodeWobbly (input.bytes.toList.map UInt64.toNat) with
  | .ok units => ⟨0, units.foldl (fun acc u => acc.push (UInt64.ofNat u)) #[]⟩
  | .error error => ⟨errorCodeOf error, #[]⟩

end ParserProofs.Runtime.KlibWobblyTF8
end

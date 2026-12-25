import ParserProofs.KlibBinary
import ParserProofs.BinaryWireEncoding

set_option warningAsError true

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

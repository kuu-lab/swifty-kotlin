import ParserProofs.Hashing
import Std.Data.HashMap

/-
Record-shaped CRC-32 checksum for the generated scan binding.
-/

namespace ParserProofs.Runtime.CRC32

open ParserProofs

structure Input where
  bytes : ByteArray
  checksum : UInt32

structure Result where
  checksum : UInt64

-- @describe word ParserProofs.Runtime.CRC32.run
def run (input : Input) : Result :=
  ⟨(crc32Resume input.checksum input.bytes.toList).toUInt64⟩

end ParserProofs.Runtime.CRC32

namespace ParserProofs.Runtime.ContentAddressedHeaderPrefix

open ParserProofs.ContentAddressedEntryHeader

structure Input where
  size : UInt64

structure Result where
  count : UInt8

-- @describe scalar ParserProofs.Runtime.ContentAddressedHeaderPrefix.run
def run (input : Input) : Result :=
  ⟨UInt8.ofNat (min input.size.toNat headerSize)⟩

end ParserProofs.Runtime.ContentAddressedHeaderPrefix

namespace ParserProofs.Runtime.ContentAddressedHeaderScan

open ParserProofs.ContentAddressedEntryHeader

structure Input where
  bytes : ByteArray

structure Result where
  offset : UInt64

-- @describe word ParserProofs.Runtime.ContentAddressedHeaderScan.run
def run (input : Input) : Result :=
  ⟨if (scanHeader input.bytes.data.toList).isSome then headerSize.toUInt64 else 0⟩

end ParserProofs.Runtime.ContentAddressedHeaderScan

namespace ParserProofs.Runtime.ContentAddressedHeaderDigestMatch

open ParserProofs.ContentAddressedEntryHeader

structure Input where
  bytes : ByteArray
  headerCount : UInt64

structure Result where
  matched : Bool

-- @describe word ParserProofs.Runtime.ContentAddressedHeaderDigestMatch.run
def run (input : Input) : Result :=
  let count := input.headerCount.toNat
  if count > input.bytes.size then ⟨false⟩
  else ⟨matchesDigest (input.bytes.data.extract 0 count).toList
      (input.bytes.data.extract count input.bytes.size).toList⟩

end ParserProofs.Runtime.ContentAddressedHeaderDigestMatch

namespace ParserProofs.Runtime.ContentAddressedHeaderEncode

open ParserProofs.ContentAddressedEntryHeader

structure Input where
  digest : ByteArray

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.ContentAddressedHeaderEncode.run
def run (input : Input) : Result :=
  let bytes := input.digest.data.toList
  if validDigest bytes then ⟨(encodeHeader bytes).toArray.map UInt8.toUInt64⟩ else ⟨#[]⟩

end ParserProofs.Runtime.ContentAddressedHeaderEncode

namespace ParserProofs.Runtime.ContentAddressedKey

structure Input where
  bytes : ByteArray
  partCount : UInt64

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

private def decode (input : Input) : Option (Array ByteArray) := do
  let mut offset := 0
  let mut parts := #[]
  for _ in [:input.partCount.toNat] do
    if offset + 8 > input.bytes.size then failure
    let mut length : UInt64 := 0
    for i in [:8] do
      length := length ||| (input.bytes[offset + i]!.toUInt64 <<< UInt64.ofNat (8 * i))
    offset := offset + 8
    let stop := offset + length.toNat
    if stop > input.bytes.size then failure
    parts := parts.push ⟨input.bytes.data.extract offset stop⟩
    offset := stop
  if offset != input.bytes.size then none else some parts

private def pack (bytes : ByteArray) : Array UInt64 := Id.run do
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then words := words.push word
  return words

-- @describe word ParserProofs.Runtime.ContentAddressedKey.run
def run (input : Input) : Result :=
  match decode input with
  | none => ⟨false, 0, #[]⟩
  | some parts =>
    let bytes := ParserProofs.ContentAddressedKey.encode parts
    ⟨true, bytes.size.toUInt64, pack bytes⟩

end ParserProofs.Runtime.ContentAddressedKey

namespace ParserProofs.Runtime.FNV1a64

structure ScanInput where
  words : Array UInt64
  byteCount : UInt64
  state : UInt64

structure ScanResult where
  state : UInt64

-- @describe word ParserProofs.Runtime.FNV1a64.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.FNV1a64.hashPacked input.state input.byteCount.toNat input.words⟩

end ParserProofs.Runtime.FNV1a64

namespace ParserProofs.Runtime.FileFingerprintSHA256

@[extern "kswiftk_lean_file_sha256_read_byte"]
opaque readByte (context index : USize) : UInt8

@[extern "kswiftk_lean_file_sha256_read_word"]
opaque readWord (context index : USize) : UInt32

@[export kswiftk_lean_file_sha256_digest]
def digest (context count : USize) : ByteArray :=
  ParserProofs.FileFingerprintSHA256.digest (fun index => readWord context index.toUSize)
    (fun index => readByte context index.toUSize) count.toNat

end ParserProofs.Runtime.FileFingerprintSHA256

set_option warningAsError true

namespace ParserProofs.Runtime.FingerprintIDNormalization

open ParserProofs.FingerprintIDNormalization

structure ScanInput where
  bytes : ByteArray
  exprCount : UInt64
  labelCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readU32LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat +
  (bytes.get! (offset + 1)).toNat * 256 +
  (bytes.get! (offset + 2)).toNat * 65536 +
  (bytes.get! (offset + 3)).toNat * 16777216

-- @describe word ParserProofs.Runtime.FingerprintIDNormalization.run
def run (input : ScanInput) : ScanResult := Id.run do
  let exprCount := input.exprCount.toNat
  let labelCount := input.labelCount.toNat
  let bytes := input.bytes
  let totalBytes := bytes.size

  let mut out : Array UInt64 := Array.mkEmpty (2 + exprCount * 3 + labelCount * 2)
  out := out.push (UInt64.ofNat exprCount)
  out := out.push (UInt64.ofNat labelCount)

  let mut exprMap : Std.HashMap Nat Nat := {}
  let mut exprNext : Nat := 0
  for i in [0:exprCount] do
    let off := i * 4
    if off + 4 > totalBytes then
      break
    let raw := readU32LE bytes off
    if raw == 4294967295 then
      out := out.push 1
      out := out.push 0
      out := out.push 0
    else
      match exprMap[raw]? with
      | some num =>
        out := out.push 0
        out := out.push (UInt64.ofNat num)
        out := out.push 0
      | none =>
        let num := exprNext
        exprMap := exprMap.insert raw num
        exprNext := exprNext + 1
        out := out.push 0
        out := out.push (UInt64.ofNat num)
        out := out.push 1

  let labelBase := exprCount * 4
  let mut labelMap : Std.HashMap Nat Nat := {}
  let mut labelNext : Nat := 0
  for i in [0:labelCount] do
    let off := labelBase + i * 4
    if off + 4 > totalBytes then
      break
    let raw := readU32LE bytes off
    match labelMap[raw]? with
    | some num =>
      out := out.push (UInt64.ofNat num)
      out := out.push 0
    | none =>
      let num := labelNext
      labelMap := labelMap.insert raw num
      labelNext := labelNext + 1
      out := out.push (UInt64.ofNat num)
      out := out.push 1

  return ⟨out⟩

end ParserProofs.Runtime.FingerprintIDNormalization

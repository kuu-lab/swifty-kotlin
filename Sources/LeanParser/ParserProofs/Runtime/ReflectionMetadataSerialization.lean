/-
Byte-array reflection metadata serialization for the generated word binding.
-/
import Std.Data.HashMap
import ParserProofs.ReflectionMetadataSerialization

set_option warningAsError true

namespace ParserProofs.Runtime.ReflectionMetadataSerialization

open ParserProofs.ReflectionMetadataSerialization

structure ScanInput where
  bytes : ByteArray
  recordCount : UInt64

structure ScanResult where
  words : Array UInt64

private structure ByteKey where
  bytes : ByteArray

private instance : BEq ByteKey where
  beq a b :=
    if a.bytes.size != b.bytes.size then
      false
    else
      Id.run do
        for i in [0:a.bytes.size] do
          if a.bytes.get! i != b.bytes.get! i then
            return false
        return true

private instance : Hashable ByteKey where
  hash key :=
    Id.run do
      let mut h : UInt64 := 14695981039346656037
      for i in [0:key.bytes.size] do
        h := (h ^^^ (key.bytes.get! i).toUInt64) * 1099511628211
      return h

private structure EncodedRecord where
  kind : UInt8
  flags : UInt8
  arity : UInt32
  fqNameIndex : UInt32
  simpleNameIndex : UInt32
  superNameIndex : UInt32
  fieldCount : UInt32
  instanceSizeWords : UInt32

private def readU32LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat +
  (bytes.get! (offset + 1)).toNat * 256 +
  (bytes.get! (offset + 2)).toNat * 65536 +
  (bytes.get! (offset + 3)).toNat * 16777216

private def readU64LE (bytes : ByteArray) (offset : Nat) : UInt64 :=
  (bytes.get! offset).toUInt64 |||
  ((bytes.get! (offset + 1)).toUInt64 <<< 8) |||
  ((bytes.get! (offset + 2)).toUInt64 <<< 16) |||
  ((bytes.get! (offset + 3)).toUInt64 <<< 24) |||
  ((bytes.get! (offset + 4)).toUInt64 <<< 32) |||
  ((bytes.get! (offset + 5)).toUInt64 <<< 40) |||
  ((bytes.get! (offset + 6)).toUInt64 <<< 48) |||
  ((bytes.get! (offset + 7)).toUInt64 <<< 56)

private def pushU16LE (out : ByteArray) (value : UInt32) : ByteArray :=
  let out := out.push (UInt8.ofNat (value.toNat &&& 0xFF))
  out.push (UInt8.ofNat ((value.toNat >>> 8) &&& 0xFF))

private def pushU32LE (out : ByteArray) (value : UInt32) : ByteArray :=
  let n := value.toNat
  let out := out.push (UInt8.ofNat (n &&& 0xFF))
  let out := out.push (UInt8.ofNat ((n >>> 8) &&& 0xFF))
  let out := out.push (UInt8.ofNat ((n >>> 16) &&& 0xFF))
  out.push (UInt8.ofNat ((n >>> 24) &&& 0xFF))

private def pushByteArray (out : ByteArray) (src : ByteArray) : ByteArray := Id.run do
  let mut acc := out
  for i in [0:src.size] do
    acc := acc.push (src.get! i)
  return acc

private def extractSimpleName (fq : ByteArray) : ByteArray := Id.run do
  let mut endIdx := fq.size
  while endIdx > 0 && fq.get! (endIdx - 1) == rmDot do
    endIdx := endIdx - 1
  if endIdx == 0 then
    return fq
  let mut startIdx := endIdx
  while startIdx > 0 && fq.get! (startIdx - 1) != rmDot do
    startIdx := startIdx - 1
  return fq.extract startIdx endIdx

private def saturateU32 (negative : Bool) (magnitude maximum : UInt64) : UInt32 :=
  if negative then 0
  else if magnitude > maximum then maximum.toUInt32
  else magnitude.toUInt32

private def serializeFast (recordCount : Nat) (bytes : ByteArray) : Option ByteArray := Id.run do
  let totalInput := bytes.size
  let mut offset : Nat := 0
  let mut records : Array EncodedRecord := Array.mkEmpty recordCount
  let mut internMap : Std.HashMap ByteKey Nat := {}
  let mut strings : Array ByteArray := #[]
  let mut stringTablePayload : Nat := 0

  for _ in [0:recordCount] do
    if totalInput < offset + 40 then
      return none
    let kind := bytes.get! offset
    let flags := bytes.get! (offset + 1) &&& 0x1F
    let arityNegative := bytes.get! (offset + 2) != 0
    let arityMagnitude := readU64LE bytes (offset + 3)
    let fieldCountPresent := bytes.get! (offset + 11) != 0
    let fieldCountNegative := bytes.get! (offset + 12) != 0
    let fieldCountMagnitude := readU64LE bytes (offset + 13)
    let instanceSizePresent := bytes.get! (offset + 21) != 0
    let instanceSizeNegative := bytes.get! (offset + 22) != 0
    let instanceSizeMagnitude := readU64LE bytes (offset + 23)
    let superPresent := bytes.get! (offset + 31) != 0
    let fqLen := readU32LE bytes (offset + 32)
    let superLen := readU32LE bytes (offset + 36)
    let stringStart := offset + 40
    let superStart := stringStart + fqLen
    let next := superStart + superLen
    if totalInput < next then
      return none

    let fqName := bytes.extract stringStart superStart
    let simpleName := extractSimpleName fqName

    let fqKey : ByteKey := ⟨fqName⟩
    let fqNameIndex ← match internMap[fqKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert fqKey idx
        strings := strings.push fqName
        stringTablePayload := stringTablePayload + 4 + fqName.size
        pure (UInt32.ofNat idx)

    let simpleKey : ByteKey := ⟨simpleName⟩
    let simpleNameIndex ← match internMap[simpleKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert simpleKey idx
        strings := strings.push simpleName
        stringTablePayload := stringTablePayload + 4 + simpleName.size
        pure (UInt32.ofNat idx)

    let superNameIndex ← if superPresent then
      let superName := bytes.extract superStart next
      let superKey : ByteKey := ⟨superName⟩
      match internMap[superKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert superKey idx
        strings := strings.push superName
        stringTablePayload := stringTablePayload + 4 + superName.size
        pure (UInt32.ofNat idx)
    else
      pure (UInt32.ofNat rmSentinel)

    let unsignedArity := saturateU32 arityNegative arityMagnitude 65535
    let fieldCount :=
      if fieldCountPresent then saturateU32 fieldCountNegative fieldCountMagnitude 4294967295
      else UInt32.ofNat rmSentinel
    let instanceSize :=
      if instanceSizePresent then saturateU32 instanceSizeNegative instanceSizeMagnitude 4294967295
      else UInt32.ofNat rmSentinel

    records := records.push {
      kind := kind
      flags := flags
      arity := unsignedArity
      fqNameIndex := fqNameIndex
      simpleNameIndex := simpleNameIndex
      superNameIndex := superNameIndex
      fieldCount := fieldCount
      instanceSizeWords := instanceSize
    }
    offset := next

  if offset != totalInput then
    return none

  let stringTableOffset := rmHeaderSize + rmRecordSize * records.size
  let totalOutputSize := stringTableOffset + 4 + stringTablePayload
  let mut out := ByteArray.emptyWithCapacity totalOutputSize
  out := pushU32LE out (UInt32.ofNat rmMagic)
  out := pushU32LE out (UInt32.ofNat rmVersion)
  out := pushU32LE out (UInt32.ofNat records.size)
  out := pushU32LE out (UInt32.ofNat stringTableOffset)

  for record in records do
    out := out.push record.kind
    out := out.push record.flags
    out := pushU16LE out record.arity
    out := pushU32LE out record.fqNameIndex
    out := pushU32LE out record.simpleNameIndex
    out := pushU32LE out record.superNameIndex
    out := pushU32LE out record.fieldCount
    out := pushU32LE out record.instanceSizeWords

  out := pushU32LE out (UInt32.ofNat strings.size)
  for strBytes in strings do
    out := pushU32LE out (UInt32.ofNat strBytes.size)
    out := pushByteArray out strBytes

  return some out

def packOutput (bytes : ByteArray) : Array UInt64 := Id.run do
  let total := bytes.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| ((bytes.get! idx).toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match serializeFast input.recordCount.toNat input.bytes with
  | some encoded => ⟨packOutput encoded⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.ReflectionMetadataSerialization

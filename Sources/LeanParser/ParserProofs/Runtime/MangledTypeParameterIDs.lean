/-
Record-shaped mangled type-parameter canonicalization for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/
import Std.Data.HashMap
import ParserProofs.MangledTypeParameterIDs

set_option warningAsError true

namespace ParserProofs.Runtime.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

structure ScanInput where
  bytes : ByteArray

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

private def pushDecimalDigits (out : ByteArray) (n : Nat) : ByteArray := Id.run do
  let digits := (Nat.repr n).toUTF8
  let mut acc := out
  for i in [0:digits.size] do
    acc := acc.push (digits.get! i)
  return acc

private def canonicalizeFast (bytes : ByteArray) : ByteArray := Id.run do
  let total := bytes.size
  let mut out := ByteArray.emptyWithCapacity total
  let mut mappings : Std.HashMap ByteKey Nat := {}
  let mut nextIndex : Nat := 0
  let mut pos : Nat := 0
  while pos < total do
    let byte := bytes.get! pos
    if byte != tByte || pos + 1 >= total then
      out := out.push byte
      pos := pos + 1
    else
      let digitStart := if bytes.get! (pos + 1) == minusByte then pos + 2 else pos + 1
      if digitStart >= total || !isDigit (bytes.get! digitStart) then
        out := out.push byte
        pos := pos + 1
      else
        let mut tokenEnd := digitStart + 1
        while tokenEnd < total && isDigit (bytes.get! tokenEnd) do
          tokenEnd := tokenEnd + 1
        let rawKey : ByteKey := ⟨bytes.extract (pos + 1) tokenEnd⟩
        let canonicalIndex ← match mappings[rawKey]? with
          | some existing => pure existing
          | none =>
            let idx := nextIndex
            mappings := mappings.insert rawKey idx
            nextIndex := nextIndex + 1
            pure idx
        out := out.push tByte
        out := pushDecimalDigits out canonicalIndex
        pos := tokenEnd
  return out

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
  ⟨packOutput (canonicalizeFast input.bytes)⟩

end ParserProofs.Runtime.MangledTypeParameterIDs

/- Length-prefixed plugin option extraction for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes. -/
import ParserProofs.PluginOptions

set_option warningAsError true

namespace ParserProofs.Runtime.PluginOptions

open ParserProofs.PluginOptions

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

private def readU64LE (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    let v : Nat :=
      (bytes.get! pos).toNat +
      (bytes.get! (pos + 1)).toNat * 256 +
      (bytes.get! (pos + 2)).toNat * 65536 +
      (bytes.get! (pos + 3)).toNat * 16777216 +
      (bytes.get! (pos + 4)).toNat * 4294967296 +
      (bytes.get! (pos + 5)).toNat * 1099511627776 +
      (bytes.get! (pos + 6)).toNat * 281474976710656 +
      (bytes.get! (pos + 7)).toNat * 72057594037927936
    some (v, pos + 8)
  else
    none

private def pushU64LE (out : ByteArray) (value : Nat) : ByteArray := Id.run do
  let mut acc := out
  let mut v := value
  for _ in [0:8] do
    acc := acc.push (UInt8.ofNat (v &&& 0xFF))
    v := v >>> 8
  return acc

private def pushSlice (out src : ByteArray) (start stop : Nat) : ByteArray := Id.run do
  let mut acc := pushU64LE out (stop - start)
  for i in [start:stop] do
    acc := acc.push (src.get! i)
  return acc

private def hasPluginPrefix (bytes : ByteArray) (start stop : Nat) : Bool :=
  stop - start >= 7 &&
  bytes.get! start == 0x70 &&
  bytes.get! (start + 1) == 0x6c &&
  bytes.get! (start + 2) == 0x75 &&
  bytes.get! (start + 3) == 0x67 &&
  bytes.get! (start + 4) == 0x69 &&
  bytes.get! (start + 5) == 0x6e &&
  bytes.get! (start + 6) == 0x3a

private def findByteInSlice (bytes : ByteArray) (start stop : Nat) (needle : UInt8) : Option Nat := Id.run do
  for i in [start:stop] do
    if bytes.get! i == needle then
      return some i
  return none

private structure OptionSlice where
  idStart : Nat
  idStop : Nat
  keyStart : Nat
  keyStop : Nat
  valStart : Nat
  valStop : Nat

private def planFast (bytes : ByteArray) : ByteArray := Id.run do
  let some (flagCount, pos0) := readU64LE bytes 0 | return ByteArray.empty
  let mut pos := pos0
  let total := bytes.size
  let mut options : Array OptionSlice := #[]
  let mut payloadBytes : Nat := 0
  for _ in [0:flagCount] do
    let some (len, start) := readU64LE bytes pos | return ByteArray.empty
    if len > total - start then
      return ByteArray.empty
    let stop := start + len
    pos := stop
    if hasPluginPrefix bytes start stop then
      if let some colon := findByteInSlice bytes (start + 7) stop colonByte then
        if let some equals := findByteInSlice bytes (colon + 1) stop equalsByte then
          let idStart := start + 7
          let keyStart := colon + 1
          let valStart := equals + 1
          options := options.push {
            idStart := idStart
            idStop := colon
            keyStart := keyStart
            keyStop := equals
            valStart := valStart
            valStop := stop
          }
          payloadBytes := payloadBytes + 24 + (colon - idStart) + (equals - keyStart) + (stop - valStart)
  if pos != total then
    return ByteArray.empty

  let mut out := ByteArray.emptyWithCapacity (8 + payloadBytes)
  out := pushU64LE out options.size
  for opt in options do
    out := pushSlice out bytes opt.idStart opt.idStop
    out := pushSlice out bytes opt.keyStart opt.keyStop
    out := pushSlice out bytes opt.valStart opt.valStop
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
  ⟨packOutput (planFast input.bytes)⟩

end ParserProofs.Runtime.PluginOptions

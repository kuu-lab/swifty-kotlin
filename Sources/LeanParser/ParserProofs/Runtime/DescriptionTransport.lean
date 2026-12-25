namespace ParserProofs.Runtime.DescriptionTransport

def readU64 (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if h : pos + 8 ≤ bytes.size then
    let v : UInt64 :=
      bytes[pos].toUInt64 |||
      (bytes[pos + 1].toUInt64 <<< 8) |||
      (bytes[pos + 2].toUInt64 <<< 16) |||
      (bytes[pos + 3].toUInt64 <<< 24) |||
      (bytes[pos + 4].toUInt64 <<< 32) |||
      (bytes[pos + 5].toUInt64 <<< 40) |||
      (bytes[pos + 6].toUInt64 <<< 48) |||
      (bytes[pos + 7].toUInt64 <<< 56)
    some (v.toNat, pos + 8)
  else
    none

def readBool (bytes : ByteArray) (pos : Nat) : Option (Bool × Nat) :=
  match readU64 bytes pos with
  | some (0, next) => some (false, next)
  | some (1, next) => some (true, next)
  | _ => none

def readFlag (bytes : ByteArray) (pos : Nat) : Option (Bool × Nat) := do
  let (value, next) ← readU64 bytes pos
  some (value != 0, next)

def readByteBool (bytes : ByteArray) (pos : Nat) : Option (Bool × Nat) :=
  if h : pos < bytes.size then
    some (bytes[pos] != 0, pos + 1)
  else
    none

def readString (bytes : ByteArray) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count ≤ bytes.size then do
    let text ← String.fromUTF8? (bytes.extract afterLength (afterLength + count))
    some (text, afterLength + count)
  else
    none

def readOptionalString (bytes : ByteArray) (pos : Nat) : Option (Option String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (0, next) => some (none, next)
  | some (1, afterPresent) => do
    let (text, next) ← readString bytes afterPresent
    some (some text, next)
  | some _ => none

/-- Read exactly `count` values in order, preserving the final state.
A failing item stops the read without attempting subsequent items. -/
@[specialize] private def readManyLoop (item : σ → Option (α × σ)) :
    Nat → σ → List α → Option (List α × σ)
  | 0, state, reversed => some (reversed.reverse, state)
  | count + 1, state, reversed => do
    let (value, next) ← item state
    readManyLoop item count next (value :: reversed)

@[inline] def readMany (item : σ → Option (α × σ)) (count : Nat) (state : σ) :
    Option (List α × σ) :=
  readManyLoop item count state []

private def readStringsLoop (bytes : ByteArray) (pos : Nat) :
    Nat → Array String → Option (List String × Nat)
  | 0, acc => some (acc.toList, pos)
  | count + 1, acc => do
    let (text, next) ← readString bytes pos
    readStringsLoop bytes next count (acc.push text)

def readStrings (bytes : ByteArray) (pos : Nat) (count : Nat) : Option (List String × Nat) :=
  if count == 0 then
    some ([], pos)
  else if pos + count * 8 ≤ bytes.size then
    readStringsLoop bytes pos count (Array.mkEmpty count)
  else
    none

def readStringList (bytes : ByteArray) (pos : Nat) : Option (List String × Nat) := do
  let (count, afterCount) ← readU64 bytes pos
  readStrings bytes afterCount count

def pushU64LE (out : ByteArray) (value : Nat) : ByteArray :=
  let v := UInt64.ofNat value
  out
    |>.push v.toUInt8
    |>.push (v >>> 8).toUInt8
    |>.push (v >>> 16).toUInt8
    |>.push (v >>> 24).toUInt8
    |>.push (v >>> 32).toUInt8
    |>.push (v >>> 40).toUInt8
    |>.push (v >>> 48).toUInt8
    |>.push (v >>> 56).toUInt8

def pushStringFrame (out : ByteArray) (text : String) : ByteArray :=
  let utf8 := text.toUTF8
  pushU64LE out utf8.size ++ utf8

/-- Append little-endian words, zero-padding only the final partial word.
The existing prefix is preserved and no byte-length word is added. -/
def appendPacked (initial : Array UInt64) (bytes : ByteArray) : Array UInt64 := Id.run do
  let total := bytes.size
  let wordCount := (total + 7) / 8
  let mut words := initial
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if h : idx < total then
        word := word ||| (bytes[idx].toUInt64 <<< UInt64.ofNat (b * 8))
    words := words.push word
  return words

def packByteArray (bytes : ByteArray) : Array UInt64 :=
  appendPacked ((Array.mkEmpty ((bytes.size + 7) / 8 + 1)).push (UInt64.ofNat bytes.size)) bytes

def packString (text : String) : Array UInt64 :=
  packByteArray text.toUTF8

end ParserProofs.Runtime.DescriptionTransport

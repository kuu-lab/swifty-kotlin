import Batteries.Data.List.Basic

namespace ParserProofs.Runtime.DescriptionTransport

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else
    none

def readBool (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  match readU64 bytes pos with
  | some (0, next) => some (false, next)
  | some (1, next) => some (true, next)
  | _ => none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then do
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else
    none

def readOptionalString (bytes : List UInt8) (pos : Nat) : Option (Option String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (0, next) => some (none, next)
  | some (1, afterPresent) => do
    let (text, next) ← readString bytes afterPresent
    some (some text, next)
  | some _ => none

def readStrings (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 => do
    let (text, next) ← readString bytes pos
    let (texts, finish) ← readStrings bytes next count
    some (text :: texts, finish)

def readStringList (bytes : List UInt8) (pos : Nat) : Option (List String × Nat) := do
  let (count, afterCount) ← readU64 bytes pos
  readStrings bytes afterCount count

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytes (bytes : List UInt8) : Array UInt64 :=
  let packed := ((bytes.toChunks 8).map packChunk).toArray
  #[UInt64.ofNat bytes.length] ++ packed

def packString (text : String) : Array UInt64 :=
  packBytes text.toUTF8.toList

end ParserProofs.Runtime.DescriptionTransport

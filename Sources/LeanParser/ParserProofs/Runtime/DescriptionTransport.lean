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

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else
      none

def readOptionalString (bytes : List UInt8) (pos : Nat) : Option (Option String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (0, next) => some (none, next)
  | some (1, afterPresent) =>
      match readString bytes afterPresent with
      | some (text, next) => some (some text, next)
      | none => none
  | some _ => none

def readStrings (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
      match readString bytes pos with
      | none => none
      | some (text, next) =>
          match readStrings bytes next count with
          | none => none
          | some (texts, finish) => some (text :: texts, finish)

def readStringList (bytes : List UInt8) (pos : Nat) : Option (List String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterCount) => readStrings bytes afterCount count

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytesLoop (bytes : List UInt8) (offset : Nat) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
      if offset < bytes.length then
        let chunk := (bytes.drop offset).take 8
        packBytesLoop bytes (offset + 8) (acc.push (packChunk chunk)) fuel
      else
        acc

def packBytes (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes 0 #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

def packString (text : String) : Array UInt64 :=
  packBytes text.toUTF8.toList

end ParserProofs.Runtime.DescriptionTransport

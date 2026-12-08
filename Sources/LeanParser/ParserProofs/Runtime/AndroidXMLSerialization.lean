/-
Byte-array Android XML serialization for the generated word binding.
Input is a flat preorder event stream with explicit depths and child counts.
-/
import ParserProofs.AndroidXMLSerialization

set_option warningAsError true

namespace ParserProofs.Runtime.AndroidXMLSerialization

open ParserProofs.AndroidXMLSerialization

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  if bytes.length < 8 then
    none
  else
    let value := (bytes.take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (length, rest) =>
    if rest.length < length then none else some (rest.take length, rest.drop length)

def readAttributes : Nat → List UInt8 → List XMLAttribute → Option (List XMLAttribute × List UInt8)
  | 0, bytes, acc => some (acc.reverse, bytes)
  | count + 1, bytes, acc =>
    match readBytes bytes with
    | none => none
    | some (key, afterKey) =>
      match readBytes afterKey with
      | none => none
      | some (value, afterValue) => readAttributes count afterValue ((key, value) :: acc)

def readEvent (bytes : List UInt8) : Option (XMLEvent × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (kind, afterKind) =>
    match readU64LE afterKind with
    | none => none
    | some (depth, afterDepth) =>
      match readBytes afterDepth with
      | none => none
      | some (name, afterName) =>
        if kind == 1 then
          match readU64LE afterName with
          | none => none
          | some (attributeCount, afterAttributeCount) =>
            match readAttributes attributeCount afterAttributeCount [] with
            | none => none
            | some (attributes, afterAttributes) =>
              match readBytes afterAttributes with
              | none => none
              | some (text, afterText) =>
                match readU64LE afterText with
                | none => none
                | some (childCount, rest) =>
                  some (.start depth name attributes text childCount, rest)
        else if kind == 0 then
          some (.end depth name, afterName)
        else
          none

def readEvents : Nat → List UInt8 → List XMLEvent → Option (List XMLEvent × List UInt8)
  | 0, bytes, acc => some (acc.reverse, bytes)
  | count + 1, bytes, acc =>
    match readEvent bytes with
    | none => none
    | some (event, rest) => readEvents count rest (event :: acc)

def parseEvents (bytes : List UInt8) : Option (List XMLEvent) :=
  match readU64LE bytes with
  | none => none
  | some (count, rest) =>
    match readEvents count rest [] with
    | some (events, []) => some events
    | _ => none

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

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes 0 #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseEvents input.bytes.toList with
  | some events => ⟨packOutput (serializeEvents events)⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.AndroidXMLSerialization

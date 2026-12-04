import ParserProofs.AllOpenSelection

namespace ParserProofs.Runtime.AllOpenSelection

open ParserProofs.AllOpenSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else none

def readStrings (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readString bytes pos with
    | none => none
    | some (text, next) =>
      match readStrings bytes next count with
      | none => none
      | some (texts, finish) => some (text :: texts, finish)

def readEntity (bytes : List UInt8) (pos : Nat) : Option (Entity × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (kind, afterKind) =>
    match readU64 bytes afterKind with
    | none => none
    | some (parent, afterParent) =>
      match readU64 bytes afterParent with
      | none => none
      | some (privateFlag, afterPrivate) =>
        match readU64 bytes afterPrivate with
        | none => none
        | some (flags, afterFlags) =>
          match readU64 bytes afterFlags with
          | none => none
          | some (annotationCount, afterCount) =>
            match readStrings bytes afterCount annotationCount with
            | none => none
            | some (annotations, finish) =>
              some (⟨kind, parent, privateFlag != 0, flags, annotations⟩, finish)

def readEntities (bytes : List UInt8) (pos : Nat) : Nat → Option (List Entity × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readEntity bytes pos with
    | none => none
    | some (entity, next) =>
      match readEntities bytes next count with
      | none => none
      | some (entities, finish) => some (entity :: entities, finish)

def parseInput (bytes : List UInt8) : Option (List String × List Entity) :=
  match readU64 bytes 0 with
  | none => none
  | some (triggerCount, afterTriggerCount) =>
    match readStrings bytes afterTriggerCount triggerCount with
    | none => none
    | some (triggers, afterTriggers) =>
      match readU64 bytes afterTriggers with
      | none => none
      | some (entityCount, afterEntityCount) =>
        match readEntities bytes afterEntityCount entityCount with
        | none => none
        | some (entities, finish) =>
          if finish == bytes.length then some (triggers, entities) else none

def packSelection (selected : List Nat) : Array UInt64 :=
  selected.foldl (fun acc index => acc.push (UInt64.ofNat index)) #[UInt64.ofNat selected.length]

def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (triggers, entities) => ⟨packSelection (selectOpen triggers entities)⟩

end ParserProofs.Runtime.AllOpenSelection

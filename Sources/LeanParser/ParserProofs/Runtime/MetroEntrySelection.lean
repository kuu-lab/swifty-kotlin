import ParserProofs.MetroEntrySelection

namespace ParserProofs.Runtime.MetroEntrySelection

open ParserProofs.MetroEntrySelection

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

def readNats (bytes : List UInt8) (pos : Nat) : Nat → Option (List Nat × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readU64 bytes pos with
    | none => none
    | some (value, next) =>
      match readNats bytes next count with
      | none => none
      | some (values, finish) => some (value :: values, finish)

def readMethod (bytes : List UInt8) (pos : Nat) : Option (MethodInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (id, afterId) =>
    match readString bytes afterId with
    | none => none
    | some (key, afterKey) =>
      match readU64 bytes afterKey with
      | none => none
      | some (flags, afterFlags) =>
        match readU64 bytes afterFlags with
        | none => none
        | some (parameterCount, finish) =>
          some (⟨id, key, (flags / 1) % 2 == 1, (flags / 2) % 2 == 1, parameterCount, (flags / 4) % 2 == 1⟩, finish)

def readMethods (bytes : List UInt8) (pos : Nat) : Nat → Option (List MethodInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readMethod bytes pos with
    | none => none
    | some (method, next) =>
      match readMethods bytes next count with
      | none => none
      | some (methods, finish) => some (method :: methods, finish)

def readOwner (bytes : List UInt8) (pos : Nat) : Option (OwnerInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (interfaceCount, afterInterfaces) =>
    match readNats bytes afterInterfaces interfaceCount with
    | none => none
    | some (interfaces, afterInterfaceList) =>
      match readU64 bytes afterInterfaceList with
      | none => none
      | some (methodCount, afterMethods) =>
        match readMethods bytes afterMethods methodCount with
        | none => none
        | some (methods, finish) => some (⟨interfaces, methods⟩, finish)

def readOwners (bytes : List UInt8) (pos : Nat) : Nat → Option (List OwnerInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readOwner bytes pos with
    | none => none
    | some (owner, next) =>
      match readOwners bytes next count with
      | none => none
      | some (owners, finish) => some (owner :: owners, finish)

def parseInput (bytes : List UInt8) : Option (List OwnerInput) :=
  match readU64 bytes 0 with
  | none => none
  | some (ownerCount, afterCount) =>
    match readOwners bytes afterCount ownerCount with
    | none => none
    | some (owners, finish) => if finish == bytes.length then some owners else none

def packSuccess (methods : List MethodInput) : Array UInt64 :=
  methods.foldl (fun acc method => acc.push (UInt64.ofNat method.id)) #[1, UInt64.ofNat methods.length]

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[2]⟩
  | some owners =>
    match firstInvalid owners with
    | some method => ⟨#[0, UInt64.ofNat method.id]⟩
    | none => ⟨packSuccess (selectEntries owners)⟩

end ParserProofs.Runtime.MetroEntrySelection

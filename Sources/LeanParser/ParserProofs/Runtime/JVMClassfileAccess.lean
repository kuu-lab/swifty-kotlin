import ParserProofs.JVMClassfileAccess

namespace ParserProofs.Runtime.JVMClassfileAccess

open ParserProofs.JVMClassfileAccess

structure ScanInput where
  bytes : ByteArray
  access : UInt64
  flags : UInt64

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  let head := bytes.take 8
  if head.length != 8 then none
  else
    let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (length, rest) =>
    let value := rest.take length
    if value.length != length then none else some (value, rest.drop length)

def readStrings (bytes : List UInt8) : Option (List UInt8 × List UInt8 × List UInt8) :=
  match readBytes bytes with
  | none => none
  | some (owner, rest1) =>
    match readBytes rest1 with
    | none => none
    | some (name, rest2) =>
      match readBytes rest2 with
      | none => none
      | some (descriptor, _) => some (owner, name, descriptor)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match readStrings input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (owner, name, descriptor) =>
    let facts := ⟨input.access.toNat, input.flags &&& 1 != 0, input.flags &&& 2 != 0, owner, name, descriptor⟩
    ⟨#[1, UInt64.ofNat (decisionBits facts)]⟩

end ParserProofs.Runtime.JVMClassfileAccess

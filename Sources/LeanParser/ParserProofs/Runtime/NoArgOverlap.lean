import ParserProofs.NoArgOverlap

namespace ParserProofs.Runtime.NoArgOverlap

open ParserProofs.NoArgOverlap

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readBool (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  if pos < bytes.length then some (bytes.getD pos 0 != 0, pos + 1) else none

def readFlags (bytes : List UInt8) (pos : Nat) : Nat → Option (List Bool × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readBool bytes pos with
    | none => none
    | some (flag, next) =>
      match readFlags bytes next count with
      | none => none
      | some (flags, finish) => some (flag :: flags, finish)

def readCtor (bytes : List UInt8) (pos : Nat) : Option (ConstructorInput × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (parameterCount, afterCount) =>
    match readU64 bytes afterCount with
    | none => none
    | some (flagCount, afterFlagCount) =>
      match readFlags bytes afterFlagCount flagCount with
      | none => none
      | some (flags, afterFlags) =>
        match readBool bytes afterFlags with
        | none => none
        | some (isPrimary, finish) => some (⟨parameterCount, flags, isPrimary⟩, finish)

def readCtors (bytes : List UInt8) (pos : Nat) : Nat → Option (List ConstructorInput × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readCtor bytes pos with
    | none => none
    | some (ctor, next) =>
      match readCtors bytes next count with
      | none => none
      | some (ctors, finish) => some (ctor :: ctors, finish)

def parseInput (bytes : List UInt8) : Option (List ConstructorInput) :=
  match readU64 bytes 0 with
  | none => none
  | some (count, afterCount) =>
    match readCtors bytes afterCount count with
    | none => none
    | some (ctors, finish) => if finish == bytes.length then some ctors else none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[2]⟩
  | some ctors => ⟨#[if shouldSkip ctors then 1 else 0]⟩

end ParserProofs.Runtime.NoArgOverlap

/-
Length-framed Glance method-table decoding for the generated word binding.
-/
import ParserProofs.GlanceActivityAction

namespace ParserProofs.Runtime.GlanceActivityActionTarget

open ParserProofs.GlanceActivityAction

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readUInt32LE : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest =>
      some (b0.toNat + b1.toNat * 256 + b2.toNat * 65536 + b3.toNat * 16777216, rest)
  | _ => none

def readFrame (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (count, rest) ← readUInt32LE bytes
  if rest.length < count then
    none
  else
    some (rest.take count, rest.drop count)

def parseMethod (bytes : List UInt8) : Option (MethodFacts × List UInt8) := do
  let (owner, afterOwner) ← readFrame bytes
  let (name, afterName) ← readFrame afterOwner
  let (descriptor, afterDescriptor) ← readFrame afterName
  match afterDescriptor with
  | flag :: rest =>
      if flag.toNat <= 1 then
        some ({ owner, name, descriptor, isStatic := flag == 1 }, rest)
      else
        none
  | [] => none

def parseMethods : Nat → List UInt8 → List MethodFacts → Option (List MethodFacts × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | count + 1, bytes, reversed =>
      match parseMethod bytes with
      | none => none
      | some (method, rest) => parseMethods count rest (method :: reversed)

def parseDefaultMethod (bytes : List UInt8) : Option (DefaultMethodFacts × List UInt8) := do
  let (name, afterName) ← readFrame bytes
  let (descriptor, rest) ← readFrame afterName
  some ({ name, descriptor }, rest)

def parseDefaultMethods : Nat → List UInt8 → List DefaultMethodFacts → Option (List DefaultMethodFacts × List UInt8)
  | 0, bytes, reversed => some (reversed.reverse, bytes)
  | count + 1, bytes, reversed =>
      match parseDefaultMethod bytes with
      | none => none
      | some (method, rest) => parseDefaultMethods count rest (method :: reversed)

def parseInput (bytes : List UInt8) : Option (List MethodFacts × List DefaultMethodFacts) := do
  let (ordinaryCount, afterOrdinaryCount) ← readUInt32LE bytes
  let (ordinary, afterOrdinary) ← parseMethods ordinaryCount afterOrdinaryCount []
  let (defaultCount, afterDefaultCount) ← readUInt32LE afterOrdinary
  let (defaults, rest) ← parseDefaultMethods defaultCount afterDefaultCount []
  if rest.isEmpty then
    some (ordinary, defaults)
  else
    none

def encodeIndex : Option Nat → UInt64
  | some index => UInt64.ofNat (index + 1)
  | none => 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[]⟩
  | some (ordinary, defaults) =>
      let scan := scanTarget ordinary defaults
      ⟨#[encodeIndex scan.reifiedIndex, encodeIndex scan.ordinaryIndex, encodeIndex scan.defaultIndex]⟩

end ParserProofs.Runtime.GlanceActivityActionTarget

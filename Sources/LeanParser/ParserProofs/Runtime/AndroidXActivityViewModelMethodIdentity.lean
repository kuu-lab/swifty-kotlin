/- Typed scan bridge for classifying one candidate AndroidX activity
   `viewModels` facade method. The byte stream is little-endian: schema,
   owner, method name, descriptor, and flags. Strings are UInt64 byte lengths
   followed by UTF-8 bytes. Flag bit 0 is the JVM static bit. -/
import ParserProofs.AndroidXActivityViewModel

namespace ParserProofs.Runtime.AndroidXActivityViewModelMethodIdentity

open ParserProofs.AndroidXActivityViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  entryShape : UInt8
  staticEntry : UInt8

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) := do
  let (count, afterLength) ← readU64 bytes pos
  if afterLength + count <= bytes.length then
    let text ← stringOfBytes ((bytes.drop afterLength).take count)
    some (text, afterLength + count)
  else none

def hasBit (flags bit : Nat) : Bool :=
  bit != 0 && (flags / bit) % 2 == 1

def parseInput (bytes : List UInt8) : Option (String × String × String × Bool) := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (owner, afterOwner) ← readString bytes afterSchema
  let (name, afterName) ← readString bytes afterOwner
  let (descriptor, afterDescriptor) ← readString bytes afterName
  let (flags, finish) ← readU64 bytes afterDescriptor
  if finish == bytes.length then some (owner, name, descriptor, hasBit flags 1) else none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (owner, name, descriptor, isStatic) =>
    let shape := ParserProofs.AndroidXActivityViewModel.entryShape owner name descriptor
    ⟨1, if shape then 1 else 0, if shape && isStatic then 1 else 0⟩

end ParserProofs.Runtime.AndroidXActivityViewModelMethodIdentity

/- Typed scan bridge for classifying one candidate `hiltViewModel` method.
   The byte stream is little-endian: schema, owner, method name, descriptor.
   Strings are UInt64 byte lengths followed by UTF-8 bytes. -/
import ParserProofs.HiltViewModel

namespace ParserProofs.Runtime.HiltViewModelMethodIdentity

open ParserProofs.HiltViewModel

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  wellFormed : UInt8
  version : UInt64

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

def parseInput (bytes : List UInt8) : Option (String × String × String) := do
  let (schema, afterSchema) ← readU64 bytes 0
  if schema != 1 then none
  let (owner, afterOwner) ← readString bytes afterSchema
  let (name, afterName) ← readString bytes afterOwner
  let (descriptor, finish) ← readString bytes afterName
  if finish == bytes.length then some (owner, name, descriptor) else none

def versionTag : Version → UInt64
  | .none => 0
  | .legacy => 1
  | .keyed => 2

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0⟩
  | some (owner, name, descriptor) => ⟨1, versionTag (classifyReified owner name descriptor)⟩

end ParserProofs.Runtime.HiltViewModelMethodIdentity

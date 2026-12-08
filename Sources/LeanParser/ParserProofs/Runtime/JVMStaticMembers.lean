import ParserProofs.JVMStaticMembers

namespace ParserProofs.Runtime.JVMStaticMembers

open ParserProofs.JVMStaticMembers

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

def readCandidate (bytes : List UInt8) (pos : Nat) : Option (Candidate × Nat) := do
  let (hasSymbol, afterSymbol) ← readBool bytes pos
  let (modifiers, afterModifiers) ← readU64 bytes afterSymbol
  let (isSuspend, afterSuspend) ← readBool bytes afterModifiers
  let (resultIsUnit, afterUnit) ← readBool bytes afterSuspend
  let (annotationCount, afterCount) ← readU64 bytes afterUnit
  let (annotations, finish) ← readStrings bytes afterCount annotationCount
  return (⟨hasSymbol, modifiers &&& modifierPrivateBit != 0,
    modifiers &&& modifierProtectedBit != 0, isSuspend, resultIsUnit, annotations⟩, finish)

def readCandidates (bytes : List UInt8) (pos : Nat) : Nat → Option (List Candidate × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readCandidate bytes pos with
    | none => none
    | some (candidate, next) =>
      match readCandidates bytes next count with
      | none => none
      | some (candidates, finish) => some (candidate :: candidates, finish)

def parseInput (bytes : List UInt8) : Option (Bool × List Candidate) := do
  let (candidateCount, afterCount) ← readU64 bytes 0
  let (ownerIsInterface, afterOwner) ← readBool bytes afterCount
  let (candidates, finish) ← readCandidates bytes afterOwner candidateCount
  if finish == bytes.length then return (ownerIsInterface, candidates) else failure

def boolWord : Bool → UInt64
  | false => 0
  | true => 1

def appendPolicy (output : Array UInt64) (policy : Policy) : Array UInt64 :=
  output.push (boolWord policy.generate)
    |>.push (UInt64.ofNat policy.access)
    |>.push (boolWord policy.isSuspend)
    |>.push (boolWord policy.resultIsUnit)
    |>.push (boolWord policy.isJvmSynthetic)
    |>.push (boolWord policy.isSynthetic)
    |>.push (boolWord policy.isMetadataHidden)
    |>.push (boolWord policy.checksParameters)

def encodePolicies (policies : List Policy) : Array UInt64 :=
  policies.foldl appendPolicy #[UInt64.ofNat policies.length]

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[]⟩
  | some (ownerIsInterface, candidates) =>
    ⟨encodePolicies (policiesFor ownerIsInterface candidates)⟩

end ParserProofs.Runtime.JVMStaticMembers

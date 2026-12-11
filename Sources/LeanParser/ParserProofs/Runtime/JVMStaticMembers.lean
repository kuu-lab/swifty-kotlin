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

def readU64 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: b4 :: b5 :: b6 :: b7 :: rest =>
    some (b0.toNat + (b1.toNat <<< 8) + (b2.toNat <<< 16) + (b3.toNat <<< 24) +
      (b4.toNat <<< 32) + (b5.toNat <<< 40) + (b6.toNat <<< 48) + (b7.toNat <<< 56), rest)
  | _ => none

def readBool (bytes : List UInt8) : Option (Bool × List UInt8) :=
  match readU64 bytes with
  | some (0, next) => some (false, next)
  | some (1, next) => some (true, next)
  | _ => none

def readString (bytes : List UInt8) : Option (String × List UInt8) :=
  match readU64 bytes with
  | none => none
  | some (count, afterLength) =>
    let payload := afterLength.take count
    if payload.length == count then
      match stringOfBytes payload with
      | some text => some (text, afterLength.drop count)
      | none => none
    else none

def readStrings (bytes : List UInt8) : Nat → Option (List String × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 =>
    match readString bytes with
    | none => none
    | some (text, next) =>
      match readStrings next count with
      | none => none
      | some (texts, finish) => some (text :: texts, finish)

def readCandidate (bytes : List UInt8) : Option (Candidate × List UInt8) := do
  let (hasSymbol, afterSymbol) ← readBool bytes
  let (modifiers, afterModifiers) ← readU64 afterSymbol
  let (isSuspend, afterSuspend) ← readBool afterModifiers
  let (resultIsUnit, afterUnit) ← readBool afterSuspend
  let (annotationCount, afterCount) ← readU64 afterUnit
  let (annotations, finish) ← readStrings afterCount annotationCount
  return (⟨hasSymbol, modifiers &&& modifierPrivateBit != 0,
    modifiers &&& modifierProtectedBit != 0, isSuspend, resultIsUnit, annotations⟩, finish)

def readCandidates (bytes : List UInt8) : Nat → Option (List Candidate × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 =>
    match readCandidate bytes with
    | none => none
    | some (candidate, next) =>
      match readCandidates next count with
      | none => none
      | some (candidates, finish) => some (candidate :: candidates, finish)

def parseInput (bytes : List UInt8) : Option (Bool × List Candidate) := do
  let (candidateCount, afterCount) ← readU64 bytes
  let (ownerIsInterface, afterOwner) ← readBool afterCount
  let (candidates, finish) ← readCandidates afterOwner candidateCount
  if finish.isEmpty then return (ownerIsInterface, candidates) else failure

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

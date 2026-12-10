import ParserProofs.AndroidResourceOverlay

/-!
Typed word binding for Android resource overlay planning.

Transport layout in `words` (one NAT-like value per word):

`[libraryCount, (present, byteCount, bytes...)×, appByteCount, appBytes...]`

Package presence is explicit so a missing package never collides with an
empty package name. Byte values must be in the UInt8 range. The output fixed
fields describe the concatenated variable word list as
`resourceInputOrder ++ extraPackageIndices`.
-/

namespace ParserProofs.Runtime.AndroidResourceOverlay

open ParserProofs.AndroidResourceOverlay

structure Input where
  words : Array UInt64
  hasAppResources : Bool

structure Result where
  valid : Bool
  inputCount : UInt64
  extraPackageCount : UInt64
  appResourceInput : UInt8
  generatesR : Bool
  selections : Array UInt64

def invalidResult : Result :=
  ⟨false, 0, 0, 0, false, #[]⟩

def aoModeCode : AOAppResourceInput → UInt8
  | .none => 0
  | .base => 1
  | .overlay => 2

def takeBytes (words : List Nat) (count : Nat) : Option (AOBytes × List Nat) :=
  if words.length < count then
    none
  else
    let taken := words.take count
    if taken.all fun word => word <= 255 then
      some (taken, words.drop count)
    else
      none

def parseLibraries : Nat → List Nat → Option (List (Option AOBytes) × List Nat)
  | 0, words => some ([], words)
  | count + 1, present :: byteCount :: rest =>
    if present == 0 && byteCount != 0 then
      none
    else if present != 0 && present != 1 then
      none
    else
      match takeBytes rest byteCount with
      | none => none
      | some (bytes, remaining) =>
        match parseLibraries count remaining with
        | none => none
        | some (libraries, tail) =>
          some ((if present == 1 then some bytes else none) :: libraries, tail)
  | _ + 1, _ => none

def decodeWords (words : List Nat) : Option (List (Option AOBytes) × AOBytes) :=
  match words with
  | [] => none
  | count :: rest =>
    match parseLibraries count rest with
    | none => none
    | some (libraries, appCount :: appRest) =>
      match takeBytes appRest appCount with
      | none => none
      | some (appPackage, tail) =>
        if tail.isEmpty then some (libraries, appPackage) else none
    | some (_, []) => none

-- @describe word
def run (input : Input) : Result :=
  let words := input.words.toList.map UInt64.toNat
  match decodeWords words with
  | none => invalidResult
  | some (libraries, appPackage) =>
    let plan := aoPlan libraries appPackage input.hasAppResources
    let selections := plan.resourceInputOrder ++ plan.extraPackageIndices
    ⟨true,
     UInt64.ofNat plan.resourceInputOrder.length,
     UInt64.ofNat plan.extraPackageIndices.length,
     aoModeCode plan.appResourceInput,
     plan.generatesR,
     selections.map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.AndroidResourceOverlay

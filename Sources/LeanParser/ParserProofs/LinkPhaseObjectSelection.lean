import Init

set_option warningAsError true

namespace ParserProofs.LinkPhaseObjectSelection

def units (value : String) : List Nat := value.toList.map Char.toNat

def matchesNonEmpty (actual expected : Option (List Nat)) : Bool :=
  match actual, expected with
  | some actualUnits, some expectedUnits =>
    !actualUnits.isEmpty && !expectedUnits.isEmpty && actualUnits == expectedUnits
  | _, _ => false

structure Input where
  manifestObjectsPresent : Bool
  manifestFormatVersion : Option Nat
  libraryKind : Option (List Nat)
  stdlibManifestHash : Option (List Nat)
  expectedStdlibManifestHash : Option (List Nat)
  compilerVersion : Option (List Nat)
  expectedCompilerVersion : Option (List Nat)
  prelinkedCompilerVersion : Option (List Nat)
  prelinkedFormatVersion : Option Nat
  prelinkedObjectIncludesRuntime : Bool
  prelinkedObjectIsUsable : Bool
  prelinkedRuntimeFingerprint : Option (List Nat)
  expectedRuntimeFingerprint : Option (List Nat)
  prelinkedLinkPlanKey : Option (List Nat)
  expectedLinkPlanKey : Option (List Nat)
  manifestTarget : Option (List Nat)
  expectedTarget : Option (List Nat)
  manifestObjectCount : Nat
  directoryObjectCount : Nat
  deriving DecidableEq, Repr

inductive Source where
  | none
  | prelinkedRuntime
  | manifestObjects
  | directoryObjects
  deriving DecidableEq, Repr

def hasCompatiblePrelinkedRuntime (input : Input) : Bool :=
  input.manifestObjectsPresent &&
    input.manifestFormatVersion == some 2 &&
    input.libraryKind == some (units "stdlib") &&
    matchesNonEmpty input.stdlibManifestHash input.expectedStdlibManifestHash &&
    matchesNonEmpty input.compilerVersion input.expectedCompilerVersion &&
    matchesNonEmpty input.prelinkedCompilerVersion input.expectedCompilerVersion &&
    input.prelinkedFormatVersion == some 1 &&
    input.prelinkedObjectIncludesRuntime &&
    input.prelinkedObjectIsUsable &&
    matchesNonEmpty input.prelinkedRuntimeFingerprint input.expectedRuntimeFingerprint &&
    matchesNonEmpty input.prelinkedLinkPlanKey input.expectedLinkPlanKey &&
    matchesNonEmpty input.manifestTarget input.expectedTarget

def selectSource (input : Input) : Source :=
  if hasCompatiblePrelinkedRuntime input then
    .prelinkedRuntime
  else if input.manifestObjectsPresent && input.manifestObjectCount > 0 then
    .manifestObjects
  else if input.directoryObjectCount > 0 then
    .directoryObjects
  else
    .none

end ParserProofs.LinkPhaseObjectSelection

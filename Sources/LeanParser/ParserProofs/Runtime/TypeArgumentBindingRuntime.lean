import SemaProofs.OverloadResolutionPlans

namespace ParserProofs.Runtime.TypeAliasConstructorBinding

open ParserProofs.TypeAliasConstructorBinding

structure BindingInput where
  words : Array UInt64
  classCount : Nat
  ownerCount : Nat
  originalCount : Nat

structure BindingResult where
  valid : Bool
  routes : Array UInt64

/-
Input words: owner presence flags, original symbols, then specialized symbols.
Output pairs: original declaration index and a source index. Sources below
ownerCount select owner arguments; the remainder select specialized variables.
-/
-- @describe word ParserProofs.Runtime.TypeAliasConstructorBinding.run
def run (input : BindingInput) : BindingResult := Id.run do
  let specializedStart := input.ownerCount + input.originalCount
  if specializedStart > input.words.size then return ⟨false, #[]⟩
  let ownerPresent := (input.words.extract 0 input.ownerCount).map (· != 0)
  let original := input.words.extract input.ownerCount specializedStart
  let specialized := input.words.extract specializedStart input.words.size
  let mut routes := #[]
  for step in plan input.classCount ownerPresent original specialized do
    let source := match step.source with
      | .owner index => index
      | .specialized index => input.ownerCount + index
    routes := routes.push step.destination.toUInt64 |>.push source.toUInt64
  return ⟨true, routes⟩

end ParserProofs.Runtime.TypeAliasConstructorBinding

namespace ParserProofs.Runtime.ExplicitTypeArgumentAssignment

structure ScanInput where
  argumentValidities : Array UInt64
  isConstructor : Bool
  hasConstructorOwner : Bool
  enclosingOwnerTypeParameterCount : UInt64
  memberClassTypeParameterCount : UInt64
  typeParameterCount : UInt64

structure ScanResult where
  targets : Array UInt64

def unassignedTarget : UInt64 := 18446744073709551615

def encodeTarget : Option Nat → UInt64
  | some target => UInt64.ofNat target
  | none => unassignedTarget

-- @describe word ParserProofs.Runtime.ExplicitTypeArgumentAssignment.run
def run (input : ScanInput) : ScanResult :=
  let validities := input.argumentValidities.toList.map (· != 0)
  let targets := ParserProofs.ExplicitTypeArgumentAssignment.plan
    validities
    input.isConstructor
    input.hasConstructorOwner
    input.enclosingOwnerTypeParameterCount.toNat
    input.memberClassTypeParameterCount.toNat
    input.typeParameterCount.toNat
  ⟨targets.map encodeTarget |>.toArray⟩

end ParserProofs.Runtime.ExplicitTypeArgumentAssignment

namespace ParserProofs.Runtime.NamedTypeArgumentDiagnostics

open ParserProofs.NamedTypeArgumentDiagnostics

structure ScanInput where
  segments : Array UInt64

structure ScanResult where
  decisions : Array UInt64

def decodeSegments : List UInt64 → List Segment
  | actual :: enclosing :: expected :: tail =>
    ⟨actual.toNat, enclosing == 1, if expected == 0 then none else some (expected.toNat - 1)⟩ ::
      decodeSegments tail
  | _ => []

def encodeDecision : Decision → UInt64
  | .keep => 0
  | .rejectQualifier => 1
  | .arityExceeded => 2

-- @describe word ParserProofs.Runtime.NamedTypeArgumentDiagnostics.run
def run (input : ScanInput) : ScanResult :=
  ⟨((plan (decodeSegments input.segments.toList)).map encodeDecision).toArray⟩

end ParserProofs.Runtime.NamedTypeArgumentDiagnostics

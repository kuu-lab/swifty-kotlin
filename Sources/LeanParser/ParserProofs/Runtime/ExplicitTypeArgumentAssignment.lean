import ParserProofs.ExplicitTypeArgumentAssignment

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

-- @describe word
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

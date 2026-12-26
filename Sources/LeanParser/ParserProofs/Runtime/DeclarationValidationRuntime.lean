import ParserProofs.StatementAndDeclarationShapePlans

set_option warningAsError true

section

/- Original module: DeclarationModifierConflicts. -/

namespace ParserProofs.Runtime.DeclarationModifierConflicts

open ParserProofs.DeclarationModifierConflicts

structure Input where
  isClass : Bool
  present : UInt32
  invalid : UInt32

structure Result where
  covered : UInt32
  emissions : Array UInt64

-- These bits match the Swift Modifiers raw values.
def modifierBit : Modifier → UInt32
  | .privateModifier => (1 : UInt32) <<< 2
  | .final => (1 : UInt32) <<< 4
  | .openModifier => (1 : UInt32) <<< 5
  | .abstract => (1 : UInt32) <<< 6
  | .sealed => (1 : UInt32) <<< 7
  | .data => (1 : UInt32) <<< 8
  | .inlineModifier => (1 : UInt32) <<< 10
  | .expect => (1 : UInt32) <<< 19
  | .actual => (1 : UInt32) <<< 20
  | .value => (1 : UInt32) <<< 21
  | .inner => (1 : UInt32) <<< 23
  | .overrideModifier => (1 : UInt32) <<< 26

-- @describe word ParserProofs.Runtime.DeclarationModifierConflicts.run
def run (input : Input) : Result :=
  let kind := if input.isClass then Kind.classDecl else Kind.member
  let has (bits : UInt32) (modifier : Modifier) := bits &&& modifierBit modifier != 0
  let plan := emissions kind (has input.present) (has input.invalid)
  let covered := plan.foldl (fun mask pair => mask ||| modifierBit pair.1) 0
  let words := plan.map fun (modifier, partner) =>
    (modifierBit modifier).toUInt64 ||| ((modifierBit partner).toUInt64 <<< 32)
  ⟨covered, words.toArray⟩

end ParserProofs.Runtime.DeclarationModifierConflicts

end

section

/- Original module: ObjectOwnerPosition. -/

namespace ParserProofs.Runtime.ObjectOwnerPosition

open ParserProofs.ObjectOwnerPosition

structure Input where
  ownerKind : UInt8
  isLocalOwner : UInt8
  isCompanion : UInt8

structure Result where
  rejected : UInt8

private def decodeOwnerKind : UInt8 → Option OwnerKind
  | 0 => some .file
  | 1 => some .function
  | 2 => some .classDecl
  | 3 => some .enumDecl
  | 4 => some .interfaceDecl
  | 5 => some .objectDecl
  | 6 => some .companionObject
  | 7 => some .enumEntry
  | 8 => some .annotationClass
  | _ => none

-- @describe scalar ParserProofs.Runtime.ObjectOwnerPosition.run
def run (input : Input) : Result :=
  match decodeOwnerKind input.ownerKind with
  | none => ⟨2⟩
  | some owner =>
    ⟨if rejectsObject owner (input.isLocalOwner != 0) (input.isCompanion != 0) then 1 else 0⟩

end ParserProofs.Runtime.ObjectOwnerPosition

end

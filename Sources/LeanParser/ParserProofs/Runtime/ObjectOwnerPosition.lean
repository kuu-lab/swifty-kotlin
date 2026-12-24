import ParserProofs.StatementAndDeclarationShapePlans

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

-- @describe scalar
def run (input : Input) : Result :=
  match decodeOwnerKind input.ownerKind with
  | none => ⟨2⟩
  | some owner =>
    ⟨if rejectsObject owner (input.isLocalOwner != 0) (input.isCompanion != 0) then 1 else 0⟩

end ParserProofs.Runtime.ObjectOwnerPosition

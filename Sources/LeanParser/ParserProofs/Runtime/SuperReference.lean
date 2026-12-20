import ParserProofs.SuperReference

namespace ParserProofs.Runtime.SuperReference

open ParserProofs.SuperReference

structure ScanInput where
  candidates : Array UInt64
  qualifier : Option UInt64
  isLabeled : Bool
  receiver : Option UInt64
  receiverName : Option UInt64
  receiverKind : SymbolKind
  enclosingClass : Option UInt64
  enumEntrySuperOwner : Option UInt64
  declarationParentKind : SymbolKind
  declarationGrandparent : Option UInt64

structure ScanResult where
  tag : UInt64
  index : UInt64

private def symbolKind : UInt64 → SymbolKind
  | 1 => .classType
  | 2 => .interface
  | 3 => .enumClass
  | 4 => .field
  | _ => .other

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let result := resolve {
    candidates := input.candidates.toList.map (fun (word : UInt64) => ⟨word >>> 3, symbolKind (word &&& 7)⟩)
    qualifier := input.qualifier
    isLabeled := input.isLabeled
    receiver := input.receiver
    receiverName := input.receiverName
    receiverKind := input.receiverKind
    enclosingClass := input.enclosingClass
    enumEntrySuperOwner := input.enumEntrySuperOwner
    declarationParentKind := input.declarationParentKind
    declarationGrandparent := input.declarationGrandparent
  }
  match result with
  | .noSuperclass => ⟨0, 0⟩
  | .noQualifiedSupertype => ⟨1, 0⟩
  | .enumEntrySuper => ⟨2, 0⟩
  | .implicitReceiver => ⟨3, 0⟩
  | .receiver => ⟨4, 0⟩
  | .direct index => ⟨5, index.toUInt64⟩

end ParserProofs.Runtime.SuperReference

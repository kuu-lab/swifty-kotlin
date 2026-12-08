import ParserProofs.SuperReference

namespace ParserProofs.Runtime.SuperReference

open ParserProofs.SuperReference

structure ScanInput where
  candidates : Array UInt64
  qualifier : UInt64
  isLabeled : Bool
  receiver : UInt64
  receiverName : UInt64
  receiverKind : UInt64
  enclosingClass : UInt64
  enumEntrySuperOwner : UInt64
  declarationParentKind : UInt64
  declarationGrandparent : UInt64

structure ScanResult where
  tag : UInt64
  index : UInt64

private def optionalWord (word : UInt64) : Option UInt64 :=
  if word == 0xffffffffffffffff then none else some word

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
    qualifier := optionalWord input.qualifier
    isLabeled := input.isLabeled
    receiver := optionalWord input.receiver
    receiverName := optionalWord input.receiverName
    receiverKind := symbolKind input.receiverKind
    enclosingClass := optionalWord input.enclosingClass
    enumEntrySuperOwner := optionalWord input.enumEntrySuperOwner
    declarationParentKind := symbolKind input.declarationParentKind
    declarationGrandparent := optionalWord input.declarationGrandparent
  }
  match result with
  | .noSuperclass => ⟨0, 0⟩
  | .noQualifiedSupertype => ⟨1, 0⟩
  | .enumEntrySuper => ⟨2, 0⟩
  | .implicitReceiver => ⟨3, 0⟩
  | .receiver => ⟨4, 0⟩
  | .direct index => ⟨5, index.toUInt64⟩

end ParserProofs.Runtime.SuperReference

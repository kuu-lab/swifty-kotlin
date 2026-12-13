import ParserProofs.Callable
import ParserProofs.Runtime.DescriptionTransport

namespace ParserProofs.Runtime.PropertyReferenceDescription

open ParserProofs.CallableReferenceDescription
open ParserProofs.Runtime.DescriptionTransport

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readOwnerKind (kind : Nat) : Option OwnerKind :=
  match kind with
  | 0 => some .none
  | 1 => some .class
  | 2 => some .interface
  | 3 => some .object
  | 4 => some .enumClass
  | 5 => some .annotationClass
  | 6 => some .other
  | _ => none

def parseInput (bytes : List UInt8) : Option PropertyReferenceFacts := do
  let (memberName, afterMemberName) ← readString bytes 0
  let (isMutable, afterMutable) ← readBool bytes afterMemberName
  let (returnTypeName, afterReturnType) ← readString bytes afterMutable
  let (hasPropertySymbol, afterHasProperty) ← readBool bytes afterReturnType
  let (rawOwnerKind, afterOwnerKind) ← readU64 bytes afterHasProperty
  let ownerKind ← readOwnerKind rawOwnerKind
  let (ownerQualifiedName, afterOwnerName) ← readString bytes afterOwnerKind
  let (extensionReceiver, finish) ← readOptionalString bytes afterOwnerName
  if finish == bytes.length then
    some ⟨memberName, isMutable, returnTypeName, hasPropertySymbol,
      ownerKind, ownerQualifiedName, extensionReceiver⟩
  else
    none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some facts => ⟨packString (renderPropertyReference facts)⟩

end ParserProofs.Runtime.PropertyReferenceDescription

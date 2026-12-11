import ParserProofs.CallableReferenceDescription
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

def parseInput (bytes : List UInt8) : Option PropertyReferenceFacts :=
  match readString bytes 0 with
  | none => none
  | some (memberName, afterMemberName) =>
      match readBool bytes afterMemberName with
      | none => none
      | some (isMutable, afterMutable) =>
          match readString bytes afterMutable with
          | none => none
          | some (returnTypeName, afterReturnType) =>
              match readBool bytes afterReturnType with
              | none => none
              | some (hasPropertySymbol, afterHasProperty) =>
                  match readU64 bytes afterHasProperty with
                  | none => none
                  | some (rawOwnerKind, afterOwnerKind) =>
                      match readOwnerKind rawOwnerKind with
                      | none => none
                      | some ownerKind =>
                          match readString bytes afterOwnerKind with
                          | none => none
                          | some (ownerQualifiedName, afterOwnerName) =>
                              match readOptionalString bytes afterOwnerName with
                              | none => none
                              | some (extensionReceiver, finish) =>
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

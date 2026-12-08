import ParserProofs.CallableReferenceDescription
import ParserProofs.Runtime.DescriptionTransport

namespace ParserProofs.Runtime.FunctionReferenceDescription

open ParserProofs.CallableReferenceDescription
open ParserProofs.Runtime.DescriptionTransport

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readTargetKind (kind : Nat) : Option TargetKind :=
  match kind with
  | 0 => some .missing
  | 1 => some .constructor
  | 2 => some .other
  | _ => none

def readFunctionType (bytes : List UInt8) (pos : Nat) : Option (FunctionTypeFacts × Nat) :=
  match readStringList bytes pos with
  | none => none
  | some (parameters, afterParameters) =>
      match readString bytes afterParameters with
      | none => none
      | some (returnType, afterReturnType) =>
          match readBool bytes afterReturnType with
          | none => none
          | some (isSuspend, finish) => some (⟨parameters, returnType, isSuspend⟩, finish)

def readSignature (bytes : List UInt8) (pos : Nat) : Option (SignatureFacts × Nat) :=
  match readOptionalString bytes pos with
  | none => none
  | some (receiver, afterReceiver) =>
      match readStringList bytes afterReceiver with
      | none => none
      | some (parameters, afterParameters) =>
          match readString bytes afterParameters with
          | none => none
          | some (returnType, finish) => some (⟨receiver, parameters, returnType⟩, finish)

def readOptionalFunctionType (bytes : List UInt8) (pos : Nat) : Option (Option FunctionTypeFacts × Nat) :=
  match readBool bytes pos with
  | none => none
  | some (false, next) => some (none, next)
  | some (true, next) =>
      match readFunctionType bytes next with
      | none => none
      | some (functionType, finish) => some (some functionType, finish)

def readOptionalSignature (bytes : List UInt8) (pos : Nat) : Option (Option SignatureFacts × Nat) :=
  match readBool bytes pos with
  | none => none
  | some (false, next) => some (none, next)
  | some (true, next) =>
      match readSignature bytes next with
      | none => none
      | some (signature, finish) => some (some signature, finish)

def parseInput (bytes : List UInt8) : Option FunctionReferenceFacts :=
  match readString bytes 0 with
  | none => none
  | some (name, afterName) =>
      match readU64 bytes afterName with
      | none => none
      | some (rawTargetKind, afterTargetKind) =>
          match readTargetKind rawTargetKind with
          | none => none
          | some targetKind =>
              match readBool bytes afterTargetKind with
              | none => none
              | some (targetIsMemberExtension, afterMemberExtension) =>
                  match readOptionalFunctionType bytes afterMemberExtension with
                  | none => none
                  | some (callableType, afterCallableType) =>
                      match readOptionalSignature bytes afterCallableType with
                      | none => none
                      | some (signature, afterSignature) =>
                          match readOptionalString bytes afterSignature with
                          | none => none
                          | some (ownerReceiver, afterOwnerReceiver) =>
                              match readOptionalString bytes afterOwnerReceiver with
                              | none => none
                              | some (innerOuter, finish) =>
                                  if finish == bytes.length then
                                    some ⟨name, callableType, signature, targetKind,
                                      targetIsMemberExtension, ownerReceiver, innerOuter⟩
                                  else
                                    none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some facts => ⟨packString (renderFunctionReference facts)⟩

end ParserProofs.Runtime.FunctionReferenceDescription

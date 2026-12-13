import ParserProofs.Callable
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

def readFunctionType (bytes : List UInt8) (pos : Nat) : Option (FunctionTypeFacts × Nat) := do
  let (parameters, afterParameters) ← readStringList bytes pos
  let (returnType, afterReturnType) ← readString bytes afterParameters
  let (isSuspend, finish) ← readBool bytes afterReturnType
  some (⟨parameters, returnType, isSuspend⟩, finish)

def readSignature (bytes : List UInt8) (pos : Nat) : Option (SignatureFacts × Nat) := do
  let (receiver, afterReceiver) ← readOptionalString bytes pos
  let (parameters, afterParameters) ← readStringList bytes afterReceiver
  let (returnType, finish) ← readString bytes afterParameters
  some (⟨receiver, parameters, returnType⟩, finish)

def readOptionalFunctionType (bytes : List UInt8) (pos : Nat) : Option (Option FunctionTypeFacts × Nat) :=
  match readBool bytes pos with
  | none => none
  | some (false, next) => some (none, next)
  | some (true, next) => do
    let (functionType, finish) ← readFunctionType bytes next
    some (some functionType, finish)

def readOptionalSignature (bytes : List UInt8) (pos : Nat) : Option (Option SignatureFacts × Nat) :=
  match readBool bytes pos with
  | none => none
  | some (false, next) => some (none, next)
  | some (true, next) => do
    let (signature, finish) ← readSignature bytes next
    some (some signature, finish)

def parseInput (bytes : List UInt8) : Option FunctionReferenceFacts := do
  let (name, afterName) ← readString bytes 0
  let (rawTargetKind, afterTargetKind) ← readU64 bytes afterName
  let targetKind ← readTargetKind rawTargetKind
  let (targetIsMemberExtension, afterMemberExtension) ← readBool bytes afterTargetKind
  let (callableType, afterCallableType) ← readOptionalFunctionType bytes afterMemberExtension
  let (signature, afterSignature) ← readOptionalSignature bytes afterCallableType
  let (ownerReceiver, afterOwnerReceiver) ← readOptionalString bytes afterSignature
  let (innerOuter, finish) ← readOptionalString bytes afterOwnerReceiver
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

import ParserProofs.JVMToJvm
import ParserProofs.Runtime.DescriptionTransport

set_option warningAsError true

section

/- Original module: JVMBootstrapMethods. -/

namespace ParserProofs.Runtime.JVMBootstrapMethods

structure ScanInput where
  -- Each method is a handle, an untruncated count, then that many argument indices.
  entries : Array UInt64
  methodCount : UInt64

inductive Status where
  | encoded
  | tooManyMethods
  | tooManyArguments
  | malformed
  deriving BEq, Repr

structure ScanResult where
  status : Status
  bytes : Array UInt64
  deriving BEq, Repr

private def appendU2 (bytes : Array UInt64) (value : UInt64) : Array UInt64 :=
  (JVMMethodParameters.encodeU2 value.toUInt16).foldl (fun acc b => acc.push b.toUInt64) bytes

-- @describe word ParserProofs.Runtime.JVMBootstrapMethods.run
def run (input : ScanInput) : ScanResult := Id.run do
  if input.methodCount > 65535 then return ⟨.tooManyMethods, #[]⟩
  let mut bytes := appendU2 #[] input.methodCount
  let mut cursor := 0
  for _ in [:input.methodCount.toNat] do
    let some handle := input.entries[cursor]? | return ⟨.malformed, #[]⟩
    let some count := input.entries[cursor + 1]? | return ⟨.malformed, #[]⟩
    if handle > 65535 then return ⟨.malformed, #[]⟩
    if count > 65535 then return ⟨.tooManyArguments, #[]⟩
    bytes := appendU2 (appendU2 bytes handle) count
    cursor := cursor + 2
    for _ in [:count.toNat] do
      let some arg := input.entries[cursor]? | return ⟨.malformed, #[]⟩
      if arg > 65535 then return ⟨.malformed, #[]⟩
      bytes := appendU2 bytes arg
      cursor := cursor + 1
  if cursor != input.entries.size then return ⟨.malformed, #[]⟩
  return ⟨.encoded, bytes⟩

end ParserProofs.Runtime.JVMBootstrapMethods

end

section

/- Original module: JVMToJvm. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.JVMAtomicMethod

open ParserProofs.JVMAtomicMethod

structure Input where
  bytes : ByteArray
  ownerSize : UInt64
  ownerIsCalleeParent : Bool
  isUserDeclaration : Bool
  java8 : Bool
  hasLabels : Bool
  hasSpread : Bool
  arity : UInt64

structure Result where
  resultCarrier : Option Carrier
  words : Array UInt64

private def carrierCode : Carrier → UInt8
  | .unit => 0
  | .boolean => 1
  | .int => 2
  | .long => 3
  | .object => 4

-- @describe word ParserProofs.Runtime.JVMAtomicMethod.run
def run (input : Input) : Result := Id.run do
  let split := input.ownerSize.toNat
  let noMethod : Result := ⟨none, #[]⟩
  if split > input.bytes.size then return noMethod
  let some owner := String.fromUTF8? (input.bytes.extract 0 split) | return noMethod
  let some member := String.fromUTF8? (input.bytes.extract split input.bytes.size) | return noMethod
  let some method := plan owner member input.ownerIsCalleeParent input.isUserDeclaration
    input.java8 input.hasLabels input.hasSpread input.arity.toNat | return noMethod
  let carriers := method.parameters.toArray.map fun carrier => (carrierCode carrier).toUInt64
  let name := method.name.toUTF8.data.map UInt8.toUInt64
  return ⟨some method.result, carriers ++ name⟩

end ParserProofs.Runtime.JVMAtomicMethod
end

section
namespace ParserProofs.Runtime.JVMClassfileAccess

open ParserProofs.JVMClassfileAccess

structure ScanInput where
  bytes : ByteArray
  access : UInt64
  flags : UInt64

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) := do
  let (value, next) ← DescriptionTransport.readU64 (bytes.take 8).toByteArray 0
  some (value, bytes.drop next)

private def readBytesAt (bytes : ByteArray) (pos : Nat) : Option (List UInt8 × Nat) := do
  let (length, start) ← DescriptionTransport.readU64 bytes pos
  let stop := start + length
  if stop ≤ bytes.size then
    some ((bytes.extract start stop).toList, stop)
  else
    none

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (value, next) ← readBytesAt bytes.toByteArray 0
  some (value, bytes.drop next)

private def readStringsAt (bytes : ByteArray) : Option (List UInt8 × List UInt8 × List UInt8) := do
  let (owner, next) ← readBytesAt bytes 0
  let (name, next) ← readBytesAt bytes next
  let (descriptor, _) ← readBytesAt bytes next
  some (owner, name, descriptor)

def readStrings (bytes : List UInt8) : Option (List UInt8 × List UInt8 × List UInt8) :=
  readStringsAt bytes.toByteArray

-- @describe word ParserProofs.Runtime.JVMClassfileAccess.run
def run (input : ScanInput) : ScanResult :=
  match readStringsAt input.bytes with
  | none => ⟨#[0]⟩
  | some (owner, name, descriptor) =>
    let facts := ⟨input.access.toNat, input.flags &&& 1 != 0, input.flags &&& 2 != 0, owner, name, descriptor⟩
    ⟨#[1, UInt64.ofNat (decisionBits facts)]⟩

end ParserProofs.Runtime.JVMClassfileAccess
end

section
/- Record-shaped JVM coroutine member decision for the generated word binding. -/

namespace ParserProofs.Runtime.JVMCoroutineMemberPlan

open ParserProofs.JVMCoroutineMemberPlan

structure Input where
  memberName : ByteArray
  argumentCount : Nat
  hasSuspendFunctionType : Bool
  suspendFunctionHasReceiver : Bool
  createCoroutineCalleeValid : Bool
  isContinuationReceiver : Bool
  isResultReceiver : Bool

structure Result where
  lowering : Lowering
  evaluateReceiver : Bool
  argumentEvaluation : ArgumentEvaluation

-- @describe word ParserProofs.Runtime.JVMCoroutineMemberPlan.run
def run (input : Input) : Result :=
  let decision := ParserProofs.JVMCoroutineMemberPlan.decide {
    member := decodeMemberName input.memberName.toList
    argumentCount := input.argumentCount
    hasSuspendFunctionType := input.hasSuspendFunctionType
    suspendFunctionHasReceiver := input.suspendFunctionHasReceiver
    createCoroutineCalleeValid := input.createCoroutineCalleeValid
    isContinuationReceiver := input.isContinuationReceiver
    isResultReceiver := input.isResultReceiver
  }
  ⟨decision.lowering, decision.evaluateReceiver, decision.argumentEvaluation⟩

end ParserProofs.Runtime.JVMCoroutineMemberPlan
end

section
namespace ParserProofs.Runtime.JVMInterfaceDefaultRoots

structure ScanInput where
  strictSubtypes : Array UInt64
  count : UInt64

structure ScanResult where
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.JVMInterfaceDefaultRoots.run
def run (input : ScanInput) : ScanResult :=
  if input.strictSubtypes.size == input.count.toNat * input.count.toNat then
    ⟨JVMInterfaceDefaultForwarders.mostSpecific input.strictSubtypes input.count.toNat⟩
  else ⟨#[]⟩

end ParserProofs.Runtime.JVMInterfaceDefaultRoots
end

section
namespace ParserProofs.Runtime.JVMMetadataClassFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  isSealed : Bool := false
  isInterface : Bool := false
  hasAnnotations : Bool := false
  isValue : Bool := false
  isFunInterface : Bool := false
  isData : Bool := false
  isInner : Bool := false
  isCompanion : Bool := false
  isObject : Bool := false
  isEnum : Bool := false
  isAnnotation : Bool := false

structure Result where
  flags : UInt16
  jvmFlags : UInt8

def kind (input : Input) : UInt16 :=
  if input.isCompanion then 384
  else if input.isObject then 320
  else if input.isEnum then 128
  else if input.isAnnotation then 256
  else if input.isInterface then 64
  else 0

-- @describe scalar ParserProofs.Runtime.JVMMetadataClassFlags.run
def run (input : Input) : Result :=
  let classModality := if input.isSealed then 48
    else modality (input.isInterface || input.access &&& ClassfileAccess.abstractMask != 0)
      (input.access &&& ClassfileAccess.finalMask == 0)
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    classModality ||| kind input ||| flag input.hasAnnotations 1 |||
    flag input.isValue 8192 ||| flag input.isFunInterface 16384 |||
    flag input.isData 1024 ||| flag input.isInner 512,
    flag input.isInterface 1 |>.toUInt8⟩

end ParserProofs.Runtime.JVMMetadataClassFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataMethodFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : Option UInt16 := none
  isPrivate : Bool := false
  isInternal : Bool := false
  isAbstract : Bool := false
  hasAnnotations : Bool := false
  isOperator : Bool := false
  isInfix : Bool := false
  isInline : Bool := false
  isSuspend : Bool := false
  isConstructor : Bool := false
  isSecondary : Bool := false
  isCustomAccessor : Bool := false
  isInlineAccessor : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataMethodFlags.run
def run (input : Input) : Result :=
  let access := input.access.getD 0
  let common := flag input.hasAnnotations 1 |||
    methodVisibility input.isPrivate input.isInternal access
  if input.isConstructor then
    ⟨common ||| flag input.isSecondary 16⟩
  else
    ⟨common ||| modality input.isAbstract (input.access.isSome && access &&& ClassfileAccess.finalMask == 0) |||
      flag input.isOperator 256 ||| flag input.isInfix 512 |||
      flag input.isInline 1024 ||| flag input.isSuspend 8192 |||
      flag input.isCustomAccessor 64 ||| flag input.isInlineAccessor 256⟩

end ParserProofs.Runtime.JVMMetadataMethodFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataParameterFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  usesInlineModifier : Bool := false
  hasDefaultValue : Bool := false
  hasAnnotations : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataParameterFlags.run
def run (input : Input) : Result :=
  ⟨flag input.usesInlineModifier 8 ||| flag input.hasDefaultValue 2 |||
    flag input.hasAnnotations 1⟩

end ParserProofs.Runtime.JVMMetadataParameterFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataPropertyFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  getterAccess : UInt16 := 0
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  isGetterAbstract : Bool := false
  isConst : Bool := false
  hasAnnotationsMethod : Bool := false
  hasSetter : Bool := false
  isLateinit : Bool := false
  hasDelegate : Bool := false
  isMovedFromInterfaceCompanion : Bool := false

structure Result where
  flags : UInt16
  jvmFlags : UInt8

-- @describe scalar ParserProofs.Runtime.JVMMetadataPropertyFlags.run
def run (input : Input) : Result :=
  let modifierBits := if input.isConst then 2048 ||| 8192
    else modality input.isGetterAbstract (input.getterAccess &&& ClassfileAccess.finalMask == 0)
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    modifierBits ||| flag input.hasAnnotationsMethod 1 ||| 512 |||
    flag input.hasSetter (256 ||| 1024) ||| flag input.isLateinit 4096 |||
    flag input.hasDelegate 32768, flag input.isMovedFromInterfaceCompanion 1 |>.toUInt8⟩

end ParserProofs.Runtime.JVMMetadataPropertyFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataTypeAliasFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  isPrivate : Bool := false
  isProtected : Bool := false
  isInternal : Bool := false
  hasAnnotations : Bool := false

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataTypeAliasFlags.run
def run (input : Input) : Result :=
  ⟨visibility input.isPrivate input.isProtected input.isInternal |||
    flag input.hasAnnotations 1⟩

end ParserProofs.Runtime.JVMMetadataTypeAliasFlags
end

section
namespace ParserProofs.Runtime.JVMMethodParameterEncoding

open ParserProofs.JVMMethodParameters

structure ScanInput where
  pairs : Array UInt64

structure ScanResult where
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.JVMMethodParameterEncoding.run
def run (input : ScanInput) : ScanResult :=
  let parameters := input.pairs.toList.map fun word =>
    { nameIndex := (word >>> 16).toUInt16, accessFlags := word.toUInt16 }
  let bytes := (encode parameters).getD []
  ⟨(bytes.map UInt8.toUInt64).toArray⟩

end ParserProofs.Runtime.JVMMethodParameterEncoding
end

section
namespace ParserProofs.Runtime.JVMMethodParameterNames

open ParserProofs.JVMMethodParameters

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  fits : Bool
  validity : Array UInt64

-- @describe word ParserProofs.Runtime.JVMMethodParameterNames.run
def run (input : ScanInput) : ScanResult :=
  -- The Swift transport terminates each UTF-8 name with 0xff, which cannot occur in UTF-8.
  let (validity, _) := input.bytes.foldl (fun (validity, valid) byte =>
    if byte == 255 then (validity.push (if valid.getD false then 1 else 0), none)
    else (validity, checkNameByte valid byte)) (#[], none)
  match countByte validity.size with
  | none => ⟨false, #[]⟩
  | some _ => ⟨true, validity⟩

end ParserProofs.Runtime.JVMMethodParameterNames
end

section
/- Record-shaped JVM Result companion lowering decision for the word binding. -/

namespace ParserProofs.Runtime.JVMResultCompanionCall

structure CallInput where
  names : ByteArray
  isResolved : Bool
  isUserDeclaration : Bool
  argumentCount : Nat
  stdlibOnly : Bool

structure CallResult where
  lowering : ParserProofs.JVMResultCompanionCall.Lowering
  argumentEvaluationCount : UInt8

private def splitNames : List UInt8 → List UInt8 × List UInt8
  | [] => ([], [])
  | 0 :: rest => ([], rest)
  | byte :: rest =>
    let (owner, callee) := splitNames rest
    (byte :: owner, callee)

-- @describe word ParserProofs.Runtime.JVMResultCompanionCall.run
def run (input : CallInput) : CallResult :=
  let (ownerName, calleeName) := splitNames input.names.toList
  let decision := ParserProofs.JVMResultCompanionCall.decide {
    ownerName := ownerName
    calleeName := calleeName
    isResolved := input.isResolved
    isUserDeclaration := input.isUserDeclaration
    argumentCount := input.argumentCount
    stdlibOnly := input.stdlibOnly
  }
  ⟨decision.lowering, decision.argumentEvaluationCount⟩

end ParserProofs.Runtime.JVMResultCompanionCall
end

section
namespace ParserProofs.Runtime.JVMSequenceSuspension

open ParserProofs.JVMSequenceSuspension

inductive ReceiverKind where
  | implicit
  | explicitThis
  | other
  deriving DecidableEq

structure Input where
  lambdaWords : Array UInt64
  position : UInt64
  functionReceiver : Option UInt64
  functionReceiverIsScope : Bool
  functionIsSuspend : Bool
  receiverKind : ReceiverKind
  receiverBinding : Option UInt64
  outerReceiver : Option UInt64
  dispatchReceiver : Option UInt64
  memberExtension : Bool
  scopeMember : Bool
  scopeExtension : Bool
  scopeCallable : Bool
  hasReceiverArgument : Bool
  stdlibBuilder : Bool

structure Result where
  position : Option UInt64

def receiverID (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

-- @describe word ParserProofs.Runtime.JVMSequenceSuspension.run
def run (input : Input) : Result := Id.run do
  let mut context := functionContext input.functionReceiver
    input.functionReceiverIsScope input.functionIsSuspend
  for index in [0:input.lambdaWords.size / 5] do
    let start := index * 5
    let words := input.lambdaWords
    context := enterLambda context {
      receiver := receiverID (words.getD start 0)
      receiverIsScope := words.getD (start + 1) 0 == 1
      declaredSuspend := words.getD (start + 2) 0 == 1
      suspendArgument := words.getD (start + 3) 0 == 1
      inlineArgument := words.getD (start + 4) 0 == 1
    }
  let receiver := match input.receiverKind with
    | .implicit => Receiver.implicit input.receiverBinding input.outerReceiver
        input.dispatchReceiver input.memberExtension
    | .explicitThis => Receiver.explicitThis input.receiverBinding
    | .other => Receiver.other
  let position := diagnosticPosition context {
    position := input.position
    receiver := receiver
    scopeMember := input.scopeMember
    scopeExtension := input.scopeExtension
    scopeCallable := input.scopeCallable
    hasReceiverArgument := input.hasReceiverArgument
    stdlibBuilder := input.stdlibBuilder
  }
  return ⟨position⟩

end ParserProofs.Runtime.JVMSequenceSuspension
end

section
namespace ParserProofs.Runtime.JvmStaticCallPlan

structure Input where
  isVirtual : Bool
  dropsReceiver : Bool
  hasArguments : Bool
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool

structure Result where
  argumentOffset : UInt8
  canThrow : Bool
  hasThrownResult : Bool
  isSuperCall : Bool
  hasQualifiedSuperType : Bool

-- @describe scalar ParserProofs.Runtime.JvmStaticCallPlan.run
def run (input : Input) : Result :=
  let plan := ParserProofs.JvmStaticLowering.callPlan
    input.isVirtual input.dropsReceiver input.hasArguments
    ⟨input.canThrow, input.hasThrownResult, input.isSuperCall,
     input.hasQualifiedSuperType⟩
  ⟨plan.argumentOffset, plan.metadata.canThrow,
   plan.metadata.hasThrownResult, plan.metadata.isSuperCall,
   plan.metadata.hasQualifiedSuperType⟩

end ParserProofs.Runtime.JvmStaticCallPlan
end

section
namespace ParserProofs.Runtime.JvmStaticWrapperLayout

structure Input where
  parameterCount : UInt64
  valueParameterCount : UInt64
  returnsUnit : Bool

structure Result where
  parameterOffset : UInt8
  returnsValue : Bool

-- @describe scalar ParserProofs.Runtime.JvmStaticWrapperLayout.run
def run (input : Input) : Result :=
  let layout := ParserProofs.JvmStaticLowering.wrapperLayout
    input.parameterCount.toNat input.valueParameterCount.toNat input.returnsUnit
  ⟨layout.parameterOffset, layout.returnsValue⟩

end ParserProofs.Runtime.JvmStaticWrapperLayout
end

end

import ParserProofs.JVMToJvm

set_option warningAsError true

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
  hasMethod : Bool
  resultCarrier : UInt8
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
  let noMethod : Result := ⟨false, 0, #[]⟩
  if split > input.bytes.size then return noMethod
  let some owner := String.fromUTF8? (input.bytes.extract 0 split) | return noMethod
  let some member := String.fromUTF8? (input.bytes.extract split input.bytes.size) | return noMethod
  let some method := plan owner member input.ownerIsCalleeParent input.isUserDeclaration
    input.java8 input.hasLabels input.hasSpread input.arity.toNat | return noMethod
  let carriers := method.parameters.toArray.map fun carrier => (carrierCode carrier).toUInt64
  let name := method.name.toUTF8.data.map UInt8.toUInt64
  return ⟨true, carrierCode method.result, carriers ++ name⟩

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

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  let head := bytes.take 8
  if head.length != 8 then none
  else
    let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (length, rest) =>
    let value := rest.take length
    if value.length != length then none else some (value, rest.drop length)

def readStrings (bytes : List UInt8) : Option (List UInt8 × List UInt8 × List UInt8) :=
  match readBytes bytes with
  | none => none
  | some (owner, rest1) =>
    match readBytes rest1 with
    | none => none
    | some (name, rest2) =>
      match readBytes rest2 with
      | none => none
      | some (descriptor, _) => some (owner, name, descriptor)

-- @describe word ParserProofs.Runtime.JVMClassfileAccess.run
def run (input : ScanInput) : ScanResult :=
  match readStrings input.bytes.toList with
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
  lowering : UInt8
  evaluateReceiver : Bool
  argumentEvaluation : UInt8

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
  ⟨decision.lowering.tag, decision.evaluateReceiver, decision.argumentEvaluation.tag⟩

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
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  isSealed : UInt8 := 0
  isInterface : UInt8 := 0
  hasAnnotations : UInt8 := 0
  isValue : UInt8 := 0
  isFunInterface : UInt8 := 0
  isData : UInt8 := 0
  isInner : UInt8 := 0
  isCompanion : UInt8 := 0
  isObject : UInt8 := 0
  isEnum : UInt8 := 0
  isAnnotation : UInt8 := 0

structure Result where
  flags : UInt16
  jvmFlags : UInt8

def kind (input : Input) : UInt16 :=
  if input.isCompanion != 0 then 384
  else if input.isObject != 0 then 320
  else if input.isEnum != 0 then 128
  else if input.isAnnotation != 0 then 256
  else if input.isInterface != 0 then 64
  else 0

-- @describe scalar ParserProofs.Runtime.JVMMetadataClassFlags.run
def run (input : Input) : Result :=
  let classModality := if input.isSealed != 0 then 48
    else modality (input.isInterface != 0 || input.access &&& ClassfileAccess.abstractMask != 0)
      (input.access &&& ClassfileAccess.finalMask == 0)
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    classModality ||| kind input ||| flag (input.hasAnnotations != 0) 1 |||
    flag (input.isValue != 0) 8192 ||| flag (input.isFunInterface != 0) 16384 |||
    flag (input.isData != 0) 1024 ||| flag (input.isInner != 0) 512,
    flag (input.isInterface != 0) 1 |>.toUInt8⟩

example : (run {isSealed := 1, isInterface := 1, access := 0x0400}).flags = 118 := rfl
example : (run {isAnnotation := 1, isInterface := 1}).flags = 294 := rfl
example : (run {isCompanion := 1, isObject := 1, access := 0x10}).flags = 390 := rfl
example : (run {isInterface := 1}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataClassFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataMethodFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  access : UInt16 := 0
  hasAccess : UInt8 := 0
  isPrivate : UInt8 := 0
  isInternal : UInt8 := 0
  isAbstract : UInt8 := 0
  hasAnnotations : UInt8 := 0
  isOperator : UInt8 := 0
  isInfix : UInt8 := 0
  isInline : UInt8 := 0
  isSuspend : UInt8 := 0
  isConstructor : UInt8 := 0
  isSecondary : UInt8 := 0
  isCustomAccessor : UInt8 := 0
  isInlineAccessor : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataMethodFlags.run
def run (input : Input) : Result :=
  let access := if input.hasAccess != 0 then input.access else 0
  let common := flag (input.hasAnnotations != 0) 1 |||
    methodVisibility (input.isPrivate != 0) (input.isInternal != 0) access
  if input.isConstructor != 0 then
    ⟨common ||| flag (input.isSecondary != 0) 16⟩
  else
    ⟨common ||| modality (input.isAbstract != 0) (input.hasAccess != 0 && access &&& ClassfileAccess.finalMask == 0) |||
      flag (input.isOperator != 0) 256 ||| flag (input.isInfix != 0) 512 |||
      flag (input.isInline != 0) 1024 ||| flag (input.isSuspend != 0) 8192 |||
      flag (input.isCustomAccessor != 0) 64 ||| flag (input.isInlineAccessor != 0) 256⟩

example : (run {}).flags = 6 := rfl
example : (run {hasAccess := 1}).flags = 22 := rfl
example : (run {hasAccess := 1, access := 0x14, isAbstract := 1}).flags = 36 := rfl
example : (run { hasAccess := 1, access := 0x14, isInternal := 1,
                 isInlineAccessor := 1, isCustomAccessor := 1 }).flags = 320 := rfl
example : (run { hasAccess := 1, access := 0x4, isAbstract := 1, isOperator := 1,
                 isConstructor := 1, isSecondary := 1, hasAnnotations := 1 }).flags = 21 := rfl

end ParserProofs.Runtime.JVMMetadataMethodFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataParameterFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  usesInlineModifier : UInt8 := 0
  hasDefaultValue : UInt8 := 0
  hasAnnotations : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataParameterFlags.run
def run (input : Input) : Result :=
  ⟨flag (input.usesInlineModifier != 0) 8 ||| flag (input.hasDefaultValue != 0) 2 |||
    flag (input.hasAnnotations != 0) 1⟩

example : (run {}).flags = 0 := rfl
example : (run {usesInlineModifier := 1, hasDefaultValue := 1, hasAnnotations := 1}).flags = 11 := rfl

end ParserProofs.Runtime.JVMMetadataParameterFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataPropertyFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  getterAccess : UInt16 := 0
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  isGetterAbstract : UInt8 := 0
  isConst : UInt8 := 0
  hasAnnotationsMethod : UInt8 := 0
  hasSetter : UInt8 := 0
  isLateinit : UInt8 := 0
  hasDelegate : UInt8 := 0
  isMovedFromInterfaceCompanion : UInt8 := 0

structure Result where
  flags : UInt16
  jvmFlags : UInt8

-- @describe scalar ParserProofs.Runtime.JVMMetadataPropertyFlags.run
def run (input : Input) : Result :=
  let modifierBits := if input.isConst != 0 then 2048 ||| 8192
    else modality (input.isGetterAbstract != 0) (input.getterAccess &&& ClassfileAccess.finalMask == 0)
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    modifierBits ||| flag (input.hasAnnotationsMethod != 0) 1 ||| 512 |||
    flag (input.hasSetter != 0) (256 ||| 1024) ||| flag (input.isLateinit != 0) 4096 |||
    flag (input.hasDelegate != 0) 32768, flag (input.isMovedFromInterfaceCompanion != 0) 1 |>.toUInt8⟩

example : (run {}).flags = 534 := rfl
example : (run {getterAccess := 0x10, isProtected := 1, hasSetter := 1}).flags = 1796 := rfl
example : (run {isGetterAbstract := 1, isConst := 1}).flags = 10758 := rfl
example : (run {isMovedFromInterfaceCompanion := 1}).jvmFlags = 1 := rfl

end ParserProofs.Runtime.JVMMetadataPropertyFlags
end

section
namespace ParserProofs.Runtime.JVMMetadataTypeAliasFlags

open ParserProofs.JVMMetadataFlags

structure Input where
  isPrivate : UInt8 := 0
  isProtected : UInt8 := 0
  isInternal : UInt8 := 0
  hasAnnotations : UInt8 := 0

structure Result where
  flags : UInt16

-- @describe scalar ParserProofs.Runtime.JVMMetadataTypeAliasFlags.run
def run (input : Input) : Result :=
  ⟨visibility (input.isPrivate != 0) (input.isProtected != 0) (input.isInternal != 0) |||
    flag (input.hasAnnotations != 0) 1⟩

example : (run {}).flags = 6 := rfl
example : (run {isPrivate := 1, isInternal := 1, hasAnnotations := 1}).flags = 3 := rfl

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
  lowering : UInt8
  argumentEvaluationCount : UInt8

private def loweringTag : ParserProofs.JVMResultCompanionCall.Lowering → UInt8
  | .passThrough => 0
  | .successCarrier => 1
  | .successBoxed => 2
  | .failureCarrier => 3
  | .failureBoxed => 4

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
  ⟨loweringTag decision.lowering, decision.argumentEvaluationCount⟩

end ParserProofs.Runtime.JVMResultCompanionCall
end

section
namespace ParserProofs.Runtime.JVMSequenceSuspension

open ParserProofs.JVMSequenceSuspension

structure Input where
  lambdaWords : Array UInt64
  position : UInt64
  functionReceiver : UInt64
  functionReceiverIsScope : Bool
  functionIsSuspend : Bool
  receiverKind : UInt8
  receiverBinding : UInt64
  outerReceiver : UInt64
  dispatchReceiver : UInt64
  memberExtension : Bool
  scopeMember : Bool
  scopeExtension : Bool
  scopeCallable : Bool
  hasReceiverArgument : Bool
  stdlibBuilder : Bool

structure Result where
  position : UInt64

def receiverID (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

-- @describe word ParserProofs.Runtime.JVMSequenceSuspension.run
def run (input : Input) : Result := Id.run do
  let mut context := functionContext (receiverID input.functionReceiver)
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
  let binding := receiverID input.receiverBinding
  let receiver := match input.receiverKind with
    | 0 => Receiver.implicit binding (receiverID input.outerReceiver)
        (receiverID input.dispatchReceiver) input.memberExtension
    | 1 => Receiver.explicitThis binding
    | _ => Receiver.other
  let position := diagnosticPosition context {
    position := input.position
    receiver := receiver
    scopeMember := input.scopeMember
    scopeExtension := input.scopeExtension
    scopeCallable := input.scopeCallable
    hasReceiverArgument := input.hasReceiverArgument
    stdlibBuilder := input.stdlibBuilder
  }
  return ⟨position.getD 0⟩

end ParserProofs.Runtime.JVMSequenceSuspension
end

section
namespace ParserProofs.Runtime.JvmStaticCallPlan

structure Input where
  isVirtual : UInt8
  dropsReceiver : UInt8
  hasArguments : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  isSuperCall : UInt8
  hasQualifiedSuperType : UInt8

structure Result where
  argumentOffset : UInt8
  canThrow : UInt8
  hasThrownResult : UInt8
  isSuperCall : UInt8
  hasQualifiedSuperType : UInt8

-- @describe scalar ParserProofs.Runtime.JvmStaticCallPlan.run
def run (input : Input) : Result :=
  let plan := ParserProofs.JvmStaticLowering.callPlan
    (input.isVirtual != 0) (input.dropsReceiver != 0) (input.hasArguments != 0)
    ⟨input.canThrow != 0, input.hasThrownResult != 0, input.isSuperCall != 0,
     input.hasQualifiedSuperType != 0⟩
  ⟨plan.argumentOffset, if plan.metadata.canThrow then 1 else 0,
   if plan.metadata.hasThrownResult then 1 else 0, if plan.metadata.isSuperCall then 1 else 0,
   if plan.metadata.hasQualifiedSuperType then 1 else 0⟩

end ParserProofs.Runtime.JvmStaticCallPlan
end

section
namespace ParserProofs.Runtime.JvmStaticWrapperLayout

structure Input where
  parameterCount : UInt64
  valueParameterCount : UInt64
  returnsUnit : UInt8

structure Result where
  parameterOffset : UInt8
  returnsValue : UInt8

-- @describe scalar ParserProofs.Runtime.JvmStaticWrapperLayout.run
def run (input : Input) : Result :=
  let layout := ParserProofs.JvmStaticLowering.wrapperLayout
    input.parameterCount.toNat input.valueParameterCount.toNat (input.returnsUnit != 0)
  ⟨layout.parameterOffset, if layout.returnsValue then 1 else 0⟩

end ParserProofs.Runtime.JvmStaticWrapperLayout
end

import ParserProofs.JVMToJvm
import ParserProofs.Runtime.JVMClassfileAndCodegenRuntime
import ParserProofs.Runtime.JVMAnnotationToSignature

section
namespace ParserProofs.Tests.JVMClassfileAccessSharedTransport

open ParserProofs.Runtime.JVMClassfileAccess

private def frame (xs : List UInt8) : List UInt8 :=
  ((List.range 8).map fun i => UInt8.ofNat (xs.length / 256 ^ i)) ++ xs
private def bytes (s : String) : List UInt8 := s.toUTF8.toList
private def wire (a b c : List UInt8) := frame a ++ frame b ++ frame c
private def sample := wire (bytes "x/C") (bytes "m") (bytes "()V")
private def scan (xs : List UInt8) (access flags : UInt64) :=
  (run ⟨xs.toByteArray, access, flags⟩).words

#guard readU64LE ([255,255,255,255,255,255,255,255,7]) == some (18446744073709551615,[7])
#guard readU64LE [0,0,0,0,0,0,0] == none
#guard readBytes (frame [255,0] ++ [9,8]) == some ([255,0],[9,8])
#guard readBytes ([255,255,255,255,255,255,255,255,7]) == none
#guard readStrings (sample ++ [255,0]) == some (bytes "x/C",bytes "m",bytes "()V")
#guard readStrings (sample.take (sample.length - 1)) == none
#guard scan sample 1 0 == #[1,24576]
#guard scan (sample ++ [255,0]) 1 0 == #[1,24576]
#guard scan (wire [255,0] [255,0] [255,0]) 1 0 == #[1,24576]
#guard scan (wire [] [] []) 0 0 == #[1,28672]
#guard scan (wire (bytes "x/C") (bytes "m$default") (bytes "()V")) 0x1009 0 == #[1,24577]
#guard scan (wire (bytes "x/C") (bytes "<clinit>") (bytes "()V")) 0 0 == #[1,4096]
#guard scan (sample.take (sample.length - 1)) 1 0 == #[0]
#guard scan [] 1 0 == #[0]

end ParserProofs.Tests.JVMClassfileAccessSharedTransport
end

section

/-! ## JVMCoroutineToSequence -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.JVMCoroutineMemberPlan

open ParserProofs.JVMCoroutineMemberPlan

example : decodeMemberName "resumeWith".toUTF8.toList = .resumeWith := by decide +kernel
example : decodeMemberName "unknown".toUTF8.toList = .other := by decide +kernel

example :
    decide {
      member := .isSuccess
      argumentCount := 0
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := false
      isResultReceiver := true
    } = ⟨.resultIsSuccess, true, .none⟩ := by decide

example :
    decide {
      member := .isSuccess
      argumentCount := 1
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := false
      isResultReceiver := true
    } = passThrough := by decide

example :
    decide {
      member := .resumeWith
      argumentCount := 1
      hasSuspendFunctionType := false
      suspendFunctionHasReceiver := false
      createCoroutineCalleeValid := false
      isContinuationReceiver := true
      isResultReceiver := true
    } = ⟨.continuationResume, true, .single⟩ := by decide

example :
    decide {
      member := .createCoroutine
      argumentCount := 1
      hasSuspendFunctionType := true
      suspendFunctionHasReceiver := true
      createCoroutineCalleeValid := true
      isContinuationReceiver := false
      isResultReceiver := false
    } = ⟨.unsupportedSuspendFunctionArity, true, .allSupplied⟩ := by decide

end ParserProofs.Tests.JVMCoroutineMemberPlan
end

section
namespace ParserProofs.Tests.JVMSequenceSuspension

open ParserProofs.JVMSequenceSuspension

private def scopeContext := functionContext (some 1) true true

private def scopeCall (receiver : Receiver) : Call :=
  { position := 42, receiver, scopeMember := true }

example : diagnosticPosition scopeContext (scopeCall (.explicitThis (some 1))) = none := rfl

example : diagnosticPosition scopeContext (scopeCall (.explicitThis (some 2))) = some 42 := rfl

example : diagnosticPosition scopeContext (scopeCall .other) = some 42 := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit (some 1) (some 2) (some 3) false)) = none := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit none (some 2) (some 1) false)) = some 42 := rfl

example : diagnosticPosition scopeContext
    (scopeCall (.implicit none (some 2) (some 3) true)) = none := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, false, false, false, true⟩)
    (scopeCall (.explicitThis none)) = some 42 := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, false, false, false, true⟩)
    (scopeCall (.explicitThis (some 1))) = none := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨some 2, true, false, true, true⟩)
    (scopeCall (.explicitThis (some 1))) = some 42 := rfl

example : diagnosticPosition (enterLambda scopeContext ⟨none, false, false, true, true⟩)
    { position := 42, receiver := .other } = none := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, scopeCallable := true, hasReceiverArgument := true } = none := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, scopeCallable := true } = some 42 := rfl

example : diagnosticPosition scopeContext
    { position := 42, receiver := .other, stdlibBuilder := true } = none := rfl

end ParserProofs.Tests.JVMSequenceSuspension
end

end

section

/-! ## JVMSerializerDefaultsExamples -/

namespace ParserProofs.Tests.JVMSerializerDefaultsExamples

open ParserProofs.Runtime.JVMSerializerDefaults

example : run ⟨13, 1, 11, false, 0⟩ = ⟨9, true, 11, 0⟩ := by decide
example : run ⟨13, 0, 11, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨10, 0, 0, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, false, 0x7fffffff⟩ = ⟨5, false, 5, 0x7fffffff⟩ := by decide
example : run ⟨3, 0, 5, false, 0x80000000⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000000⟩ = ⟨5, false, 5, 0xffffffff80000000⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000001⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨4, 0, 6, true, 0x8000000000000000⟩ = ⟨6, false, 6, 0x8000000000000000⟩ := by decide
example : run ⟨5, 0, 7, true, 0⟩ = ⟨7, false, 7, 0x80000000⟩ := by decide
example : run ⟨6, 0, 8, true, 0⟩ = ⟨8, false, 8, 0x8000000000000000⟩ := by decide
example : run ⟨13, 0, 9, true, 0⟩ = ⟨0, false, 0, 0⟩ := by decide

end ParserProofs.Tests.JVMSerializerDefaultsExamples

namespace ParserProofs.Tests.JVMMetadataFlags

open ParserProofs
open ParserProofs.JVMMetadataFlags

example (isProtected isInternal : Bool) : visibility true isProtected isInternal = 2 := rfl
example : visibility false true true = 4 := rfl
example : methodVisibility false true ClassfileAccess.protectedMask = 0 := rfl
example : methodVisibility false false ClassfileAccess.protectedMask = 4 := rfl
example : methodVisibility false false 0x0002 = 6 := rfl

end ParserProofs.Tests.JVMMetadataFlags

namespace ParserProofs.Tests.JVMMetadataClassFlags

open ParserProofs.Runtime.JVMMetadataClassFlags

example : (run {isSealed := true, isInterface := true, access := 0x0400}).flags = 118 := rfl
example : (run {isAnnotation := true, isInterface := true}).flags = 294 := rfl
example : (run {isCompanion := true, isObject := true, access := 0x10}).flags = 390 := rfl
example : (run {isInterface := true}).jvmFlags = 1 := rfl

end ParserProofs.Tests.JVMMetadataClassFlags

namespace ParserProofs.Tests.JVMMetadataMethodFlags

open ParserProofs.Runtime.JVMMetadataMethodFlags

example : (run {}).flags = 6 := rfl
example : (run {access := some 0}).flags = 22 := rfl
example : (run {access := some 0x14, isAbstract := true}).flags = 36 := rfl
example : (run { access := some 0x14, isInternal := true,
                 isInlineAccessor := true, isCustomAccessor := true }).flags = 320 := rfl
example : (run { access := some 0x4, isAbstract := true, isOperator := true,
                 isConstructor := true, isSecondary := true, hasAnnotations := true }).flags = 21 := rfl

end ParserProofs.Tests.JVMMetadataMethodFlags

namespace ParserProofs.Tests.JVMMetadataParameterFlags

open ParserProofs.Runtime.JVMMetadataParameterFlags

example : (run {}).flags = 0 := rfl
example : (run {usesInlineModifier := true, hasDefaultValue := true, hasAnnotations := true}).flags = 11 := rfl

end ParserProofs.Tests.JVMMetadataParameterFlags

namespace ParserProofs.Tests.JVMMetadataPropertyFlags

open ParserProofs.Runtime.JVMMetadataPropertyFlags

example : (run {}).flags = 534 := rfl
example : (run {getterAccess := 0x10, isProtected := true, hasSetter := true}).flags = 1796 := rfl
example : (run {isGetterAbstract := true, isConst := true}).flags = 10758 := rfl
example : (run {isMovedFromInterfaceCompanion := true}).jvmFlags = 1 := rfl

end ParserProofs.Tests.JVMMetadataPropertyFlags

namespace ParserProofs.Tests.JVMMetadataTypeAliasFlags

open ParserProofs.Runtime.JVMMetadataTypeAliasFlags

example : (run {}).flags = 6 := rfl
example : (run {isPrivate := true, isInternal := true, hasAnnotations := true}).flags = 3 := rfl

end ParserProofs.Tests.JVMMetadataTypeAliasFlags

end

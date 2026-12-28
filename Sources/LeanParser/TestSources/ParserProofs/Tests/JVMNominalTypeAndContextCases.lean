import ParserProofs.JVMNominalTypeValidationPlans
import ParserProofs.Runtime.JVMCallsContextRuntime
import ParserProofs.Runtime.JVMJavaToKotlinClassMap
import ParserProofs.Runtime.JVMCastToClasspath

section

/- Original test module: JVMTypeAndContextRoutingCases. -/

namespace ParserProofs.Tests.JVMContextScalarRouting

open ParserProofs.Runtime

example (memberExtension : Bool) :
    (JVMImplicitReceiverPlan.run ⟨memberExtension⟩).candidates =
      JVMImplicitReceiverFFI.compute memberExtension := rfl

example (input : JVMImportedContextArgumentMode.Input) :
    (JVMImportedContextArgumentMode.run input).mode =
      JVMImportedContextArgumentsFFI.compute input.contextCount input.sourceCount
        input.signatureContextCount input.signatureParameterCount input.hasReceiver
        input.hasContextMapping := rfl

#guard (JVMImplicitReceiverPlan.run ⟨false⟩).candidates == 0x04030201
#guard (JVMImplicitReceiverPlan.run ⟨true⟩).candidates == 0x040301
#guard (JVMImportedContextArgumentMode.run ⟨1, 1, 0, 2, false, false⟩).mode == 1
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 1, 1, false, false⟩).mode == 2
#guard (JVMImportedContextArgumentMode.run ⟨1, 0, 0, 0, false, false⟩).mode == 0

end ParserProofs.Tests.JVMContextScalarRouting

section

/- Original module: JVMTypeCheckSelection. -/

namespace ParserProofs.Tests.JVMTypeCheckSelection

open ParserProofs.JVMTypeCheckSelection

example : decideCast ⟨true, true, true, true, some .mutableList, true, true, false⟩ = .runtimeToken := by decide
example : decideCast ⟨true, true, false, true, some .mutableList, true, true, false⟩ = .inlineReified := by decide
example : decideCast ⟨true, true, false, false, some .mutableList, true, true, false⟩ = .mutableSafe := by decide
example : decideCast ⟨false, true, false, false, some .mutableList, true, true, false⟩ = .mutableUnsafeNullable := by decide
example : decideCast ⟨false, true, false, false, some .mutableList, false, true, false⟩ = .mutableUnsafeNonNull := by decide
example : decideCast ⟨false, true, false, false, none, false, true, true⟩ = .referenceUnsafeNullError := by decide
example : decideCast ⟨false, true, false, false, none, true, true, true⟩ = .referenceUnsafeConvert := by decide
example : decideCast ⟨true, false, false, false, none, true, true, true⟩ = .referenceSafeInstanceOf := by decide
example : decideCast ⟨true, false, false, false, none, true, true, false⟩ = .unsupportedSafeCast := by decide
example : castInlineOperation ⟨false, true, false, true, none, false, false, true⟩ = 1 := by decide
example : castInlineOperation ⟨true, true, false, true, none, false, false, true⟩ = 2 := by decide
example : castInlineOperation ⟨true, true, true, true, none, false, false, true⟩ = 0 := by decide

example : decideInstanceCheck ⟨true, true, some .mutableList, false, false, true⟩ = .runtimeToken := by decide
example : decideInstanceCheck ⟨false, true, some .mutableList, false, false, true⟩ = .inlineReified := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, false, false, true⟩ = .needReferenceFacts := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, false, true⟩ = .unsupported := by decide
example : decideInstanceCheck ⟨false, false, some .mutableList, true, true, true⟩ = .mutableCollectionCheck := by decide
example : decideInstanceCheck ⟨false, false, none, true, true, true⟩ = .referenceInstanceOf := by decide
example : instanceNullIsInstance ⟨false, false, some .mutableList, true, true, true⟩ = true := by decide
example : instanceNullIsInstance ⟨false, false, none, true, true, false⟩ = false := by decide
example : instanceNullIsInstance ⟨true, false, some .mutableList, false, false, true⟩ = false := by decide

end ParserProofs.Tests.JVMTypeCheckSelection

end

end

section

/- Original test module: JVMJavaNominalTypeCases. -/

section

/-! ## JVMJavaAncestryCases -/

namespace ParserProofs.Tests.JVMJavaAncestryCases

open ParserProofs.JVMJavaAncestry

#guard classify #[[4], [5], [], [], [5, 5], [4], []] == #[1, 2, 4, 8, 3, 3, 0]
#guard classify #[[1], [2], [3], [0]] == #[15, 15, 15, 15]

end ParserProofs.Tests.JVMJavaAncestryCases

end

section

/-! ## JVMJavaToKotlinClassMap -/

namespace ParserProofs.Tests.JVMJavaToKotlinClassMap

open ParserProofs.JVMJavaToKotlinClassMap

example : referenceType "java/lang/String" = some "kotlin.String" := by decide +kernel
example : referenceType "java/lang/Class" = some "java.lang.Class<*>" := by decide +kernel
example : referenceType "java/util/Map$Entry" = some "kotlin.collections.Map.Entry<*, *>" := by decide +kernel
example : referenceType "java/lang/Void" = none := by decide +kernel
example : referenceType "java/util/SequencedCollection" = some "kotlin.collections.Collection<*>" := by decide +kernel

example : mappedException "java/lang/RuntimeException" = some "kotlin.RuntimeException" := by decide +kernel
example : mappedException "java/lang/IllegalStateException" = none := by decide +kernel
example : isJavaLangException "java/lang/IllegalStateException" = true := by decide +kernel
example : isJavaLangException "java/util/NoSuchElementException" = false := by decide +kernel
example : mappedException "java/lang/Integer" = none := by decide +kernel

example : supertypeName false "java/lang/Object" = some (some "kotlin.Any") := by decide +kernel
example : supertypeName true "java/lang/Enum" = some none := by decide +kernel
example : supertypeName false "java/lang/Record" = some none := by decide +kernel
example : supertypeName false "java/lang/Exception" = some (some "kotlin.Exception") := by decide +kernel
example : supertypeName false "java/lang/Number" = none := by decide +kernel
example : supertypeName true "java/lang/Number" = some (some "kotlin.Number") := by decide +kernel
example : supertypeName true "java/util/Map" = some (some "kotlin.collections.Map") := by decide +kernel
example : supertypeName true "java/util/AbstractList" = none := by decide +kernel

example : signatureBase "java/util/Map$Entry" = some "kotlin.collections.Map.Entry" := by decide +kernel
example : signatureBase "java/lang/Class" = none := by decide +kernel

example : annotationType "java/lang/Class" = some "kotlin.reflect.KClass<*>" := by decide +kernel
example : annotationType "java/lang/String" = none := by decide +kernel

example : resolvesToKotlinDecl true "java/lang/CharSequence" = true := by decide +kernel
example : resolvesToKotlinDecl true "java/lang/Object" = false := by decide +kernel

example : primitiveArrayOf "kotlin.Int" = some "kotlin.IntArray" := by decide +kernel
example : primitiveArrayOf "kotlin.Unit" = none := by decide +kernel

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : rows.length = 57 ∧ (rows.map (fun row => (row.kind, row.name))).Nodup := by native_decide

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : (classRow "java/lang/Comparable").columns =
    [(columnMappedType, "kotlin.Comparable<*>"), (columnReference, "kotlin.Comparable<*>"),
     (columnSupertype, "kotlin.Comparable"), (columnSignatureBase, "kotlin.Comparable")] ∧
    (classRow "java/lang/Comparable").tags = tagMapped ||| tagSupertypeRequiresCovered := by cbv

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : (run ⟨ByteArray.empty⟩).words[0]! = UInt64.ofNat encode.length := by native_decide

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard packOutput [] == #[0]

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard packOutput [255] == #[1, 255]

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard packOutput [0, 1, 2, 3, 4, 5, 6, 255] == #[8, 0xFF06050403020100]

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard packOutput [0, 1, 2, 3, 4, 5, 6, 255, 128] == #[9, 0xFF06050403020100, 128]

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard packOutput (List.replicate 17 255) == #[17, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF, 255]

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
#guard (run ⟨ByteArray.empty⟩).words[1]! == 57

end ParserProofs.Tests.JVMJavaToKotlinClassMap

end

end

section

namespace ParserProofs.Tests.JVMStaticMemberWire

open ParserProofs.Runtime.JVMStaticMembers
open ParserProofs.Runtime.DescriptionTransport (pushU64LE pushStringFrame)

private def words (values : List Nat) : ByteArray :=
  values.foldl pushU64LE ByteArray.empty

private def rowA : ByteArray := pushStringFrame (words [1, 12, 1, 0, 1]) "JvmStatic"
private def rowB : ByteArray := words [0, 0, 0, 1, 0]
private def candidateA : ParserProofs.JVMStaticMembers.Candidate :=
  ⟨true, true, true, true, false, ["JvmStatic"]⟩
private def candidateB : ParserProofs.JVMStaticMembers.Candidate :=
  ⟨false, false, false, false, true, []⟩

-- Zero rows preserve arbitrary cursors; the following reader starts at the actual cursor.
#guard decide (readCandidates ByteArray.empty 17 0 = some ([], 17))
#guard decide (readCandidates (ByteArray.mk #[99] ++ rowA ++ rowB ++ ByteArray.mk #[77]) 1 2 =
  some ([candidateA, candidateB], 1 + rowA.size + rowB.size))
#guard decide (parseInput (words [2, 1] ++ rowA ++ rowB) = some (true, [candidateA, candidateB]))
-- Reject non-Boolean words and incomplete nested string frames.
#guard decide (readCandidates (words [2, 0, 0, 0, 0]) 0 1 = none)
#guard decide (readCandidates (words [1, 0, 2, 0, 0]) 0 1 = none)
#guard decide (readCandidates (words [1, 0, 0, 2, 0]) 0 1 = none)
#guard decide (readCandidates (words [1, 0, 0, 0, 1, 2] ++ ByteArray.mk #[65]) 0 1 = none)
#guard decide (parseInput (words [1, 0] ++ rowA ++ ByteArray.mk #[77]) = none)
#guard decide (parseInput (words [1, 2] ++ rowA) = none)

end ParserProofs.Tests.JVMStaticMemberWire

end

section
namespace ParserProofs.Tests.JvmRecordParameterDiagnostics

private def diagnosticsWords (bytes : Array UInt8) (params supers properties : UInt64) : Array UInt64 :=
  (ParserProofs.Runtime.JvmRecordValidation.run
    ⟨ByteArray.mk bytes, params, supers, properties⟩).words

#guard diagnosticsWords #[1,0,0,0,1] 0 0 0 == #[1,4,0]
#guard diagnosticsWords #[1,0,0,0,1,0,1] 1 0 0 == #[0]
#guard diagnosticsWords #[1,0,0,0,1,1,1] 1 0 0 == #[1,5,0]
#guard diagnosticsWords #[1,0,0,0,1,1,1,0,1] 2 0 0 == #[2,5,0,6,0]
#guard diagnosticsWords #[1,0,0,0,1,0,1,1,0,2,3] 3 0 0 == #[3,6,0,5,0,5,0]
-- Parameter diagnostics precede delegated/class-supertype and additional-field diagnostics.
#guard diagnosticsWords #[1,0,0,0,1,1,1,0,1,1,1,1,0,0,1,1,0] 2 2 2 ==
  #[5,5,0,6,0,7,0,8,1,9,0]
#guard diagnosticsWords #[1,1,0,0,1,1,1,0,1] 2 0 0 == #[1,0,0]
#guard diagnosticsWords #[1,0,0,0,1,1] 1 0 0 == #[0]
#guard diagnosticsWords #[1,0,0,0,1,1,1,0] 1 0 0 == #[0]
#guard diagnosticsWords #[1,0,0,0,1] 18446744073709551615 0 0 == #[0]

end ParserProofs.Tests.JvmRecordParameterDiagnostics
end

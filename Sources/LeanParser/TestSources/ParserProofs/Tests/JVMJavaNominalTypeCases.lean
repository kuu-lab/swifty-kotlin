import ParserProofs.JVMNominalTypeValidationPlans
import ParserProofs.Runtime.JVMJavaToKotlinClassMap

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

example : referenceType "java/lang/String" = some "kotlin.String" := by native_decide
example : referenceType "java/lang/Class" = some "java.lang.Class<*>" := by native_decide
example : referenceType "java/util/Map$Entry" = some "kotlin.collections.Map.Entry<*, *>" := by native_decide
example : referenceType "java/lang/Void" = none := by native_decide
example : referenceType "java/util/SequencedCollection" = some "kotlin.collections.Collection<*>" := by native_decide

example : mappedException "java/lang/RuntimeException" = some "kotlin.RuntimeException" := by native_decide
example : mappedException "java/lang/IllegalStateException" = none := by native_decide
example : isJavaLangException "java/lang/IllegalStateException" = true := by native_decide
example : isJavaLangException "java/util/NoSuchElementException" = false := by native_decide
example : mappedException "java/lang/Integer" = none := by native_decide

example : supertypeName false "java/lang/Object" = some (some "kotlin.Any") := by native_decide
example : supertypeName true "java/lang/Enum" = some none := by native_decide
example : supertypeName false "java/lang/Record" = some none := by native_decide
example : supertypeName false "java/lang/Exception" = some (some "kotlin.Exception") := by native_decide
example : supertypeName false "java/lang/Number" = none := by native_decide
example : supertypeName true "java/lang/Number" = some (some "kotlin.Number") := by native_decide
example : supertypeName true "java/util/Map" = some (some "kotlin.collections.Map") := by native_decide
example : supertypeName true "java/util/AbstractList" = none := by native_decide

example : signatureBase "java/util/Map$Entry" = some "kotlin.collections.Map.Entry" := by native_decide
example : signatureBase "java/lang/Class" = none := by native_decide

example : annotationType "java/lang/Class" = some "kotlin.reflect.KClass<*>" := by native_decide
example : annotationType "java/lang/String" = none := by native_decide

example : resolvesToKotlinDecl true "java/lang/CharSequence" = true := by native_decide
example : resolvesToKotlinDecl true "java/lang/Object" = false := by native_decide

example : primitiveArrayOf "kotlin.Int" = some "kotlin.IntArray" := by native_decide
example : primitiveArrayOf "kotlin.Unit" = none := by native_decide

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : rows.length = 57 ∧ (rows.map (fun row => (row.kind, row.name))).Nodup := by native_decide

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : (classRow "java/lang/Comparable").columns =
    [(columnMappedType, "kotlin.Comparable<*>"), (columnReference, "kotlin.Comparable<*>"),
     (columnSupertype, "kotlin.Comparable"), (columnSignatureBase, "kotlin.Comparable")] ∧
    (classRow "java/lang/Comparable").tags = tagMapped ||| tagSupertypeRequiresCovered := by native_decide

open ParserProofs.Runtime.JVMJavaToKotlinClassMap in
example : (run ⟨ByteArray.empty⟩).words[0]! = UInt64.ofNat encode.length := by native_decide

end ParserProofs.Tests.JVMJavaToKotlinClassMap

end

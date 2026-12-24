import ParserProofs.Runtime.JVMToJvm
import ParserProofs.Runtime.JVMAnnotationToTailrec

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

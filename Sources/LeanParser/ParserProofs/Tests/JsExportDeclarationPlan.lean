import ParserProofs.Runtime.PlatformInteropRuntime
import ParserProofs.Runtime.PlatformInteropRuntime

namespace ParserProofs.Tests.JsExportDeclarationPlan

open ParserProofs.JsExportDeclarationPlan
open ParserProofs.GeneratedEnumCodes

example : declarationCheck .classLike (.declaration true true false) = some .members := rfl
example : declarationCheck .classLike (.member .publicMember) = none := rfl
example : declarationCheck .constructor (.member .publicMember) = some .constructorParameters := rfl
example : declarationCheck .other (.declaration true true true) = none := rfl
example : declarationCheck .property (.member .publicMember) = some .property := rfl

example : (Runtime.JsExportDeclarationPlan.run ⟨1, 0, 0, 1, 1, 0⟩).check = 1 := by native_decide
example : (Runtime.JsExportDeclarationPlan.run ⟨4, 1, UInt8.ofNat swiftVisibilityPublic, 0, 0, 0⟩).check = 4 := by native_decide
example : (Runtime.JsExportDeclarationPlan.run ⟨2, 1, UInt8.ofNat swiftVisibilityPrivate, 0, 0, 0⟩).check = 0 := by native_decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨1⟩
    (plan.first, plan.second, plan.third) = (1, 2, 3) := by native_decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨0⟩
    (plan.first, plan.second, plan.third) = (2, 3, 0) := by native_decide

end ParserProofs.Tests.JsExportDeclarationPlan

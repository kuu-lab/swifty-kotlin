import ParserProofs.Runtime.PlatformInteropRuntime

namespace ParserProofs.Tests.JsExportDeclarationPlan

open ParserProofs.JsExportDeclarationPlan

example : declarationCheck .classLike (.declaration true true false) = some .members := rfl
example : declarationCheck .classLike (.member .publicMember) = none := rfl
example : declarationCheck .constructor (.member .publicMember) = some .constructorParameters := rfl
example : declarationCheck .other (.declaration true true true) = none := rfl
example : declarationCheck .property (.member .publicMember) = some .property := rfl

example : (Runtime.JsExportDeclarationPlan.run ⟨.function, false, .privateMember, true, true, false⟩).check = some .function := by decide
example : (Runtime.JsExportDeclarationPlan.run ⟨.constructor, true, .publicMember, false, false, false⟩).check = some .constructorParameters := by decide
example : (Runtime.JsExportDeclarationPlan.run ⟨.property, true, .privateMember, false, false, false⟩).check = none := by decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨true⟩
    (plan.first, plan.second, plan.third) = (some .suspendDiagnostic, some .parameters, some .returnType) := by decide

example :
    let plan := Runtime.JsExportFunctionChecks.run ⟨false⟩
    (plan.first, plan.second, plan.third) = (some .parameters, some .returnType, none) := by decide

end ParserProofs.Tests.JsExportDeclarationPlan

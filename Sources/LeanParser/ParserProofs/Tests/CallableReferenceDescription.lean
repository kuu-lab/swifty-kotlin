import ParserProofs.CallableReferenceDescription

namespace ParserProofs.Tests.CallableReferenceDescription

open ParserProofs.CallableReferenceDescription

example : functionForm
    { name := "top"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := none
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := none
      innerConstructorOuterTypeName := none } = .topLevel := by native_decide

example : functionForm
    { name := "member"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := none
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := some "sample.Owner"
      innerConstructorOuterTypeName := none } = .member := by native_decide

example : functionForm
    { name := "extend"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := some ⟨some "kotlin.String", [], "kotlin.Unit"⟩
      targetKind := .other
      targetIsMemberExtension := true
      ownerReceiverTypeName := some "sample.Owner"
      innerConstructorOuterTypeName := none } = .memberExtension := by native_decide

example : functionForm
    { name := "extend"
      callableType := some ⟨[], "kotlin.Unit", false⟩
      signature := some ⟨some "kotlin.String", [], "kotlin.Unit"⟩
      targetKind := .other
      targetIsMemberExtension := false
      ownerReceiverTypeName := none
      innerConstructorOuterTypeName := none } = .extension := by native_decide

example : propertyForm
    { memberName := "top"
      isMutable := true
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .none
      ownerQualifiedName := ""
      extensionReceiverTypeName := none } = .topLevel := by native_decide

example : propertyForm
    { memberName := "member"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .interface
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := none } = .member := by native_decide

example : propertyForm
    { memberName := "memberExtension"
      isMutable := true
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .enumClass
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := some "kotlin.String" } = .memberExtension := by native_decide

example : propertyForm
    { memberName := "extension"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := true
      ownerKind := .none
      ownerQualifiedName := ""
      extensionReceiverTypeName := some "kotlin.String" } = .extension := by native_decide

example : propertyForm
    { memberName := "missing"
      isMutable := false
      returnTypeName := "kotlin.Int"
      hasPropertySymbol := false
      ownerKind := .class
      ownerQualifiedName := "sample.Owner"
      extensionReceiverTypeName := some "kotlin.String" } = .unresolved := by native_decide

end ParserProofs.Tests.CallableReferenceDescription

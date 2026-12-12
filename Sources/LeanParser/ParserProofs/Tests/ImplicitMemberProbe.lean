import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.ImplicitMemberProbe

open ParserProofs.ImplicitMemberProbe

private def shape (kind : ExpressionKind) : ArgumentShape :=
  ⟨kind, .notBinary, .notUnary, .other⟩

example : acquisitionMethod (shape .intLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .longLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .uintLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .ulongLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .floatLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .doubleLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .charLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .nullLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .boolLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .stringLiteral) = .inferLiteral := by native_decide
example : acquisitionMethod (shape .stringTemplate) = .stringType := by native_decide
example : acquisitionMethod (shape .nameRef) = .inferNameRefThenCompanion := by native_decide
example : acquisitionMethod ⟨.binary, .equal, .notUnary, .other⟩ = .booleanType := by native_decide
example : acquisitionMethod ⟨.binary, .logicalOr, .notUnary, .other⟩ = .booleanType := by native_decide
example : acquisitionMethod ⟨.binary, .add, .notUnary, .other⟩ = .unavailable := by native_decide
example : acquisitionMethod ⟨.binary, .elvis, .notUnary, .other⟩ = .unavailable := by native_decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by native_decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryMinus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by native_decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .longLiteral⟩ = .unavailable := by native_decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .logicalNot, .intLiteral⟩ = .unavailable := by native_decide
example : acquisitionMethod (shape .other) = .unavailable := by native_decide
example :
    methodsForShapes [
      shape .boolLiteral,
      shape .nameRef,
      ⟨.binary, .lessThan, .notUnary, .other⟩,
      ⟨.unaryExpr, .notBinary, .unaryMinus, .intLiteral⟩,
      shape .stringTemplate
    ] = [
      .inferLiteral,
      .inferNameRefThenCompanion,
      .booleanType,
      .inferSignedIntegerUnary,
      .stringType
    ] := by native_decide

end ParserProofs.Tests.ImplicitMemberProbe

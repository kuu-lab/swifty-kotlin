import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.ImplicitMemberProbe

open ParserProofs.ImplicitMemberProbe

private def shape (kind : ExpressionKind) : ArgumentShape :=
  ⟨kind, .notBinary, .notUnary, .other⟩

example : acquisitionMethod (shape .intLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .longLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .uintLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .ulongLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .floatLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .doubleLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .charLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .nullLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .boolLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .stringLiteral) = .inferLiteral := by decide
example : acquisitionMethod (shape .stringTemplate) = .stringType := by decide
example : acquisitionMethod (shape .nameRef) = .inferNameRefThenCompanion := by decide
example : acquisitionMethod ⟨.binary, .equal, .notUnary, .other⟩ = .booleanType := by decide
example : acquisitionMethod ⟨.binary, .logicalOr, .notUnary, .other⟩ = .booleanType := by decide
example : acquisitionMethod ⟨.binary, .add, .notUnary, .other⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.binary, .elvis, .notUnary, .other⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryMinus, .intLiteral⟩ =
    .inferSignedIntegerUnary := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .unaryPlus, .longLiteral⟩ = .unavailable := by decide
example : acquisitionMethod ⟨.unaryExpr, .notBinary, .logicalNot, .intLiteral⟩ = .unavailable := by decide
example : acquisitionMethod (shape .other) = .unavailable := by decide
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
    ] := by decide

end ParserProofs.Tests.ImplicitMemberProbe

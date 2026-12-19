import ParserProofs.ImplicitItUsage

namespace ParserProofs.Tests.ImplicitItUsage

open ParserProofs.ImplicitItUsage

private def itNode : Node := ⟨kindNameRef, flagItReference, []⟩
private def otherNameNode : Node := ⟨kindNameRef, 0, []⟩
private def implicitLambda (body : Nat) : Node := ⟨kindLambdaLiteral, flagLambdaImplicitIt, [body]⟩
private def explicitItLambda (body : Nat) : Node := ⟨kindLambdaLiteral, flagLambdaExplicitIt, [body]⟩
private def explicitOtherLambda (body : Nat) : Node := ⟨kindLambdaLiteral, 0, [body]⟩

-- Direct use at the root.
#eval usesImplicitIt #[itNode] == true

-- An implicit nested lambda shadows the outer parameter.
#eval usesImplicitIt #[implicitLambda 1, itNode] == false

-- An explicit parameter named `it` also shadows the outer parameter.
#eval usesImplicitIt #[explicitItLambda 1, itNode] == false

-- An explicit parameter with another name does not shadow the outer `it`.
#eval usesImplicitIt #[explicitOtherLambda 1, itNode] == true

-- A non-`it` reference is ignored even when reachable.
#eval usesImplicitIt #[explicitOtherLambda 1, otherNameNode] == false

-- Cycles terminate and still report a reachable use exactly once semantically.
#eval usesImplicitIt #[⟨kindBlockExpr, 0, [0, 1]⟩, itNode] == true

end ParserProofs.Tests.ImplicitItUsage

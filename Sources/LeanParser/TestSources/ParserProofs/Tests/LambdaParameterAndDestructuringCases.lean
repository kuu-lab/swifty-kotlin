import ParserProofs.Runtime.TypeSAMSubtypeRuntime
import ParserProofs.FrontendExpressionsClosures
import ParserProofs.LambdaAndDestructuring

section

/-! ## EmptyLambdaParamType -/

set_option warningAsError true

namespace TypeArguments.FFI

def emptyLambdaParamTypeInput (kinds : List Kind) : Input :=
  { count := kinds.length
    read := fun index => { kind := kinds[index]?.getD .eof } }

theorem emptyLambdaParamTypeScanSkipsNestedArrowThenFindsFirstTopLevelArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput
        [.identifier, .openParen, .identifier, .colon, .arrow, .identifier, .closeParen,
          .colon, .arrow, .identifier, .colon, .arrow])
      0 {} false 13 = some 8 := by
  rfl

theorem emptyLambdaParamTypeScanFindsFirstTopLevelArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput
        [.identifier, .colon, .arrow, .identifier, .colon, .arrow])
      0 {} false 7 = some 2 := by
  rfl

theorem emptyLambdaParamTypeScanRejectsNonAdjacentArrow :
    findEmptyLambdaParamTypeArrow
      (emptyLambdaParamTypeInput [.identifier, .colon, .identifier, .arrow])
      0 {} false 5 = none := by
  rfl

end TypeArguments.FFI

end

section

/-! ## ImplicitItUsage -/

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

end

section

/-! ## LocalDestructuring -/

namespace ParserProofs.LocalDestructuring.Tests

private def input (tokens : List Kind) : Input := ⟨tokens.length, fun index => tokens[index]?.getD .other⟩

-- Local and lambda patterns both match their own delimiter kind. Local recovery
-- skips empty or invalid entries and accepts aliases without `val` or `var`.
example : scan (input [.valKeyword, .missing, .openParen, .comma, .discard, .comma, .comma,
    .name, .openAngle, .name, .comma, .name, .closeAngle, .assign, .name, .comma,
    .closeParen, .assign, .name]) 1 false =
    some ⟨2, 16, 18, [⟨none, none, .existing⟩, ⟨some 7, some 14, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .name, .assign, .name, .comma,
    .varKeyword, .name, .assign, .discard, .comma, .closeBracket, .assign, .name]) 0 true =
    some ⟨0, 11, 13, [⟨some 2, some 4, .immutable⟩, ⟨some 7, none, .mutable⟩]⟩ := by decide

example : scan (input [.openParen, .valKeyword, .name, .comma, .varKeyword, .name,
    .closeParen, .assign, .name]) 0 true =
    some ⟨0, 6, 8, [⟨some 2, none, .immutable⟩, ⟨some 5, none, .mutable⟩]⟩ := by decide

example : scan (input [.valKeyword, .openParen, .valKeyword, .name, .closeParen, .assign, .name]) 1 false =
    some ⟨1, 4, 6, [⟨some 2, none, .existing⟩]⟩ := by decide

example : scan (input [.valKeyword, .openBracket, .valKeyword, .closeBracket, .assign, .name]) 1 false =
    some ⟨1, 3, 5, [⟨some 2, none, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .other, .comma, .name, .assign,
    .comma, .name, .closeBracket, .assign]) 0 true =
    some ⟨0, 8, 10, [⟨some 4, none, .existing⟩, ⟨some 7, none, .existing⟩]⟩ := by decide

example : scan (input [.openBracket, .valKeyword, .name, .comma, .name,
    .closeBracket, .assign, .name]) 0 true = none := by decide

example : scan (input [.openParen, .name, .openBracket, .closeParen, .assign, .name]) 0 true =
    some ⟨0, 3, 5, [⟨some 1, none, .existing⟩]⟩ := by decide

example : scan (input [.openParen, .name, .openParen, .closeParen, .closeBracket,
    .assign, .name]) 0 true = none := by decide

example : scan (input [.openParen, .name, .closeParen, .name]) 0 true = none := by decide

example : scan (input [.openParen, .comma, .other, .comma, .closeParen, .assign, .name]) 0 true = none := by decide

end ParserProofs.LocalDestructuring.Tests

end

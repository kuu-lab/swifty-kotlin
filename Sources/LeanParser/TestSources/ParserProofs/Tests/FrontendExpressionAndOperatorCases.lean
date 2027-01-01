import ParserProofs.FrontendExpressionsClosures
import ParserProofs.Runtime.FrontendExpressionsClosuresRuntime
import ParserProofs.FrontendOperators
import ParserProofs.Runtime.FrontendOperatorsRuntime
import ParserProofs.Runtime.FrontendControlFlowRuntime


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section

/-! ## AnonymousFunctionStart -/

namespace ParserProofs.Tests.AnonymousFunctionStart

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n
def funKeyword : Nat := bit 0
def lparen : Nat := bit 1
def rparen : Nat := bit 2
def lessThan : Nat := bit 5
def greaterThan : Nat := bit 6
def dot : Nat := bit 7
def identifier : Nat := bit 13

#guard afStartsAnonymousFunction [funKeyword, lparen] == true
#guard afStartsAnonymousFunction [funKeyword, dot, lparen] == true
#guard afStartsAnonymousFunction [funKeyword, bit 11, lparen] == false
#guard afStartsAnonymousFunction [funKeyword, rparen, greaterThan, lparen] == false
#guard afStartsAnonymousFunction [identifier, lparen] == false
#guard afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, lparen] == true
#guard afStartsAnonymousFunction [funKeyword, lparen, identifier, rparen, dot, identifier, lparen] == false
#guard afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen, identifier, rparen, bit 14, dot, identifier, lparen] == false

theorem generic_parameter_list_accepted :
    afStartsAnonymousFunction [funKeyword, lessThan, identifier, greaterThan, lparen] = true := by
  decide

theorem named_declaration_rejected :
    afStartsAnonymousFunction [funKeyword, identifier, lparen] = false := by
  decide

-- Maximal outer scan and receiver lookahead: the optional nullable separator
-- followed by the declaration name at index 4297 is the last observable word.
private def tightWindow : List Nat :=
  [funKeyword] ++ (List.replicate 99 [lessThan, greaterThan]).flatten ++
    [lparen] ++ List.replicate 4094 identifier ++ [rparen, bit 14, dot, identifier]

#guard tightWindow.length == 4298
#guard afStartsAnonymousFunction (tightWindow.take 4297) == true
#guard afStartsAnonymousFunction tightWindow == false
#guard afStartsAnonymousFunction (tightWindow ++ [identifier]) == false

example (words : List Nat) :
    afStartsAnonymousFunction (words.take 4298) = afStartsAnonymousFunction words :=
  afStartsAnonymousFunction_prefix_window words

end ParserProofs.Tests.AnonymousFunctionStart

end

section

/-! ## ExpressionStart -/

namespace ParserProofs.Tests.ExpressionStart

open ParserProofs.ExpressionStart

example : canStartExpression .identifier = true := by decide
example : canStartExpression .intLiteral = true := by decide
example : canStartExpression .stringQuote = true := by decide
example : canStartExpression .ifKeyword = true := by decide
example : canStartExpression .declarationModifierKeyword = true := by decide
example : canStartExpression .softKeyword = true := by decide
example : canStartExpression .lParen = true := by decide
example : canStartExpression .minus = true := by decide
example : canStartExpression .doubleColon = true := by decide
example : canStartExpression .other = false := by decide
example : canStartExpression .eof = false := by decide

end ParserProofs.Tests.ExpressionStart

end

section

/-! ## InnermostExpr -/

namespace ParserProofs.Tests

open ParserProofs

def mk (s e id : Nat) : IEEntry := ⟨s, e, id⟩

-- single containing entry.
example : ieScan #[mk 10 20 1] 15 = some 1 := by decide

-- nested entries: innermost (narrowest) wins.
example : ieScan #[mk 10 40 1, mk 12 20 2] 15 = some 2 := by decide

-- outside all ranges: no result.
example : ieScan #[mk 10 20 1] 25 = none := by decide

-- endpoints are inclusive.
example : ieScan #[mk 10 20 1] 10 = some 1 := by decide
example : ieScan #[mk 10 20 1] 20 = some 1 := by decide

-- same-width overlap: smallest ID wins.
example : ieScan #[mk 10 20 5, mk 10 20 3] 15 = some 3 := by decide

-- zero-width entry matches its own position.
example : ieScan #[mk 10 10 1] 10 = some 1 := by decide
example : ieScan #[mk 10 10 1] 11 = none := by decide

-- entries starting after the offset are excluded.
example : ieScan #[mk 10 20 1, mk 30 40 2] 15 = some 1 := by decide

-- wide outer + narrow inner + non-containing middle.
example : ieScan #[mk 0 100 1, mk 10 20 2, mk 50 60 3] 15 = some 2 := by decide

-- empty index.
example : ieScan (#[] : Array IEEntry) 10 = none := by decide

-- scan matches spec on a wider instance.
example : ieScan #[mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 =
    ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 := by decide

-- and the spec itself picks the narrowest with smallest id.
example : ieSpec [mk 0 100 1, mk 5 50 2, mk 10 20 3, mk 10 20 4, mk 30 40 5] 15 = some 3 := by decide

end ParserProofs.Tests

end

section

/-! ## LabeledLambdaBinding -/

namespace ParserProofs.LabeledLambdaBinding

example : bindsToPostfix [.openBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .closeBrace, .other] = false := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace] = false := by decide
example : bindsToPostfix [.other, .closeBrace, .postfixSuffix] = false := by decide

end ParserProofs.LabeledLambdaBinding

end
end

section
section
namespace ParserProofs.Tests.BinaryOperators

open ParserProofs.BinaryOperators

example : binaryOperator .plus .none = some .add := by decide
example : binaryOperator .questionColon .none = some .elvis := by decide
example : binaryOperator .dotDotLt .none = some .rangeUntil := by decide
example : binaryOperator .identifier .downTo = some .downTo := by decide
example : binaryOperator .identifier .step = some .step := by decide
example : binaryOperator .identifier .other = none := by decide
example : precedence .multiply = 120 := by decide
example : precedence .downTo = 95 := by decide
example : precedence .elvis = 90 := by decide
example : precedence .logicalOr = 50 := by decide
example : isRightAssociative .elvis = true := by decide
example : isRightAssociative .add = false := by decide

end ParserProofs.Tests.BinaryOperators

end

section
namespace ParserProofs

-- token-code regression table for the Swift/Lean boundary
#guard decide (pfDispatchWords 6 80 80 = .call)
#guard decide (pfDispatchWords 8 80 80 = .indexedAccess)
#guard decide (pfDispatchWords 4 80 80 = .memberAccess)
#guard decide (pfDispatchWords 24 80 80 = .safeMemberAccess)
#guard decide (pfDispatchWords 1 80 80 = .typeArguments)
#guard decide (pfDispatchWords 23 80 80 = .nullableReference)
#guard decide (pfDispatchWords 10 80 80 = .trailingLambda)
#guard decide (pfDispatchWords 2001 80 80 = .incrementDecrement)
#guard decide (pfDispatchWords 2002 80 80 = .incrementDecrement)
#guard decide (pfDispatchWords 31 80 80 = .nullAssert)
#guard decide (pfDispatchWords 25 80 80 = .callableReference)

-- identifier(19) + label bit(1024), then `@` (3), then `{` (10)
#guard decide (pfDispatchWords (19 + 1024) 3 10 = .labeledTrailingLambda)
#guard decide (pfDispatchWords (19 + 1024) 80 80 = .stop)
#guard decide (pfDispatchWords (19 + 1024) 3 80 = .stop)

-- non-suffix heads stop
#guard decide (pfDispatchWords 29 80 80 = .stop) -- semicolon
#guard decide (pfDispatchWords 18 80 80 = .stop) -- eof
#guard decide (pfDispatchWords 35 80 80 = .stop) -- plus
#guard decide (pfDispatchWords 80 80 80 = .stop) -- missing lookahead

-- legacy start predicate keeps the exact old token set
#guard decide (pfIsSuffixStart .typeArguments)
#guard decide (pfIsSuffixStart .call)
#guard decide (pfIsSuffixStart .trailingLambda)
#guard decide (pfIsSuffixStart .indexedAccess)
#guard decide (pfIsSuffixStart .incrementDecrement)
#guard decide (pfIsSuffixStart .nullAssert)
#guard decide (pfIsSuffixStart .callableReference)
#guard decide (pfIsSuffixStart .memberAccess)
#guard decide (pfIsSuffixStart .safeMemberAccess)
#guard decide (!pfIsSuffixStart .nullableReference)
#guard decide (!pfIsSuffixStart .labeledTrailingLambda)
#guard decide (!pfIsSuffixStart .stop)

end ParserProofs

end


section
namespace ParserProofs.Tests.CompoundAssignmentBinding

open ParserProofs.Runtime.CompoundAssignmentFFI

#guard (run ⟨2, 255, 0, 0, 0, 0⟩).plan == 3
#guard (run ⟨2, 255, 0, 1, 0, 0⟩).plan == 0
#guard (run ⟨2, 0, 255, 0, 0, 0⟩).plan == 5
#guard (run ⟨6, 0, 0, 0, 0, 255⟩).plan == 6
#guard (run ⟨255, 255, 255, 255, 255, 255⟩).plan == 0

end ParserProofs.Tests.CompoundAssignmentBinding
end
end

section
namespace ParserProofs.Tests.FreshFlowOwnershipWire

open ParserProofs.Runtime.FreshFlowOwnership

private def wire (words : Array UInt64) : UInt8 × Array UInt64 :=
  let result := run ⟨words⟩
  (result.valid, result.functions)

private def freshFrame : Array UInt64 := #[1, 1, 0, 0, 1, 4, 0, 0, 4, 0]

#guard wire #[0, 0] == (1, #[])
#guard wire freshFrame == (1, #[0])
#guard wire #[1, 2, 0, 0, 0, 1, 4, 0, 0, 4, 0] == (1, #[0])
#guard wire #[1, 1, 0, 0, 2, 7, 0, 0, 3, 0, 1, 4, 1] == (1, #[0])
#guard wire #[1, 1, 0, 0, 1, 6, 0, 0, 2, 0, 4, 0] == (1, #[])
#guard wire #[1, 1, 0, 0, 1, 6, 0, 0, 6, 0, 4, 0] == (1, #[])
#guard wire #[1, 1, 0, 0, 1, 5, 0, 0, 4, 0, 5] == (1, #[])
#guard wire #[2, 2, 0, 1, 1, 1, 1, 4, 0, 0, 4, 0, 0, 1, 5, 1, 0, 0, 4, 0] == (1, #[0, 1])
#guard (List.range freshFrame.size).all fun n => wire (freshFrame.extract 0 n) == (0, #[])
#guard
  ([#[], #[0, 0, 0], freshFrame.push 0, #[0xffffffffffffffff], #[1, 0xffffffffffffffff],
    #[1, 0, 0xffffffffffffffff], #[1, 1, 0, 0, 0xffffffffffffffff, 0],
    #[1, 1, 0, 0, 0, 0xffffffffffffffff], #[1, 1, 1, 0, 0, 0],
    #[1, 1, 0, 1, 1, 0, 0], #[1, 1, 0, 0, 1, 1, 7], #[1, 1, 0, 0, 1, 2, 0, 1],
    #[1, 1, 0, 0, 1, 3, 1, 0, 1], #[1, 1, 0, 0, 1, 3, 3, 0, 1],
    #[1, 1, 0, 0, 1, 1, 0, 0]] : List (Array UInt64)).all
    fun words => wire words == (0, #[])

end ParserProofs.Tests.FreshFlowOwnershipWire
end

section
namespace ParserProofs.Tests.TrailingLambdaSuffixScanWire

-- Preserve the public reversed-scan functions even for arbitrary depths and bit combinations.
#guard ParserProofs.tlaCallSuffixRev [2, 1, 256] 0
#guard ParserProofs.tlaCallSuffixRev [1, 1, 256] 2
#guard ParserProofs.tlaCallSuffixRev [1, 8] 0
#guard ParserProofs.tlaCallSuffixRev [3, 1, 256] 0
#guard !(ParserProofs.tlaCallSuffixRev [3, 256] 0)
#guard !(ParserProofs.tlaCallSuffixRev [1, 256] (2^130))
#guard ParserProofs.tlaTypeArgumentsRev [128, 64, 128] 0
#guard !(ParserProofs.tlaTypeArgumentsRev [128, 64, 2] 0)
#guard ParserProofs.tlaTypeArgumentsRev [192, 64, 256] 0
#guard !(ParserProofs.tlaTypeArgumentsRev [192, 256] 0)
#guard !(ParserProofs.tlaTypeArgumentsRev [64, 256] (2^130))

private def acceptWire (words : Array UInt64) : UInt64 :=
  (ParserProofs.Runtime.TrailingLambdaAcceptance.run ⟨words⟩).accept

#guard acceptWire #[256, 1, 2] == 1
#guard acceptWire #[1, 256, 2] == 0
#guard acceptWire #[256, 1, 256, 1, 2, 2] == 1
#guard acceptWire #[256, 64, 256, 128] == 1
#guard acceptWire #[64, 256, 128] == 0
#guard acceptWire #[256, 64, 256, 64, 256, 128, 128] == 1
#guard acceptWire #[2, 64, 256, 128] == 0
#guard acceptWire #[] == 0

end ParserProofs.Tests.TrailingLambdaSuffixScanWire
end

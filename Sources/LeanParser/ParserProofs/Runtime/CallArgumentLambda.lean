import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

inductive CallArgumentExpressionStart where
  | expression | lambda | parenthesizedLambda
  deriving DecidableEq

def callArgumentExpressionStart (first second : Kind) : CallArgumentExpressionStart :=
  match first, second with
  | .openBrace, _ => .lambda
  | .openParen, .openBrace => .parenthesizedLambda
  | _, _ => .expression

theorem callArgumentStartsLambdaAtBrace :
    callArgumentExpressionStart .openBrace second = .lambda := rfl

theorem callArgumentStartsParenthesizedLambdaIff :
    callArgumentExpressionStart first second = .parenthesizedLambda ↔
      first = .openParen ∧ second = .openBrace := by
  cases first <;> simp [callArgumentExpressionStart]
  case openParen => cases second <;> decide

def parenthesizedLambdaFallback (start : Nat) (parsed : Bool) (next : Kind) : Option Nat :=
  if parsed && next == .closeParen then none else some start

theorem parenthesizedLambdaAcceptsWhenClosed :
    parenthesizedLambdaFallback start true .closeParen = none := rfl

theorem parenthesizedLambdaRewindsOnFailure :
    parenthesizedLambdaFallback start false next = some start := by
  simp [parenthesizedLambdaFallback]

theorem parenthesizedLambdaRewindsWithoutClose (unclosed : next ≠ .closeParen) :
    parenthesizedLambdaFallback start parsed next = some start := by
  simp [parenthesizedLambdaFallback, unclosed]

def CallArgumentExpressionStart.code : CallArgumentExpressionStart → Nat
  | .expression => 0
  | .lambda => 1
  | .parenthesizedLambda => 2

end TypeArguments.FFI

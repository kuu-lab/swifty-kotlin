import ParserProofs.LocalDestructuring

set_option warningAsError true

namespace ParserProofs.LabeledLambdaBinding

inductive Kind where
  | openBrace | closeBrace | postfixSuffix | other
  deriving DecidableEq, Repr

def scanKind : Kind → ParserProofs.LocalDestructuring.Kind
  | .openBrace => .openBrace
  | .closeBrace => .closeBrace
  | _ => .other

/-- True when the brace scan started at the lambda's opening brace reaches its
    outer close and the following token starts a postfix suffix. The outer-close
    scan is the proved shared scan from `LocalDestructuring`; unclosed input fails. -/
def bindsToPostfix (tokens : List Kind) : Bool :=
  match tokens with
  | .openBrace :: _ =>
      let read := fun index => scanKind (tokens.getD index .other)
      match ParserProofs.LocalDestructuring.outerClose read .openBrace .closeBrace 1 0 (tokens.length - 1) with
      | some close => (tokens.getD (close + 1) .other == .postfixSuffix || tokens.getD (close + 1) .other == .openBrace)
      | none => false
  | _ => false

example : bindsToPostfix [.openBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace, .closeBrace, .postfixSuffix] := by decide
example : bindsToPostfix [.openBrace, .closeBrace, .other] = false := by decide
example : bindsToPostfix [.openBrace, .openBrace, .closeBrace] = false := by decide
example : bindsToPostfix [.other, .closeBrace, .postfixSuffix] = false := by decide

end ParserProofs.LabeledLambdaBinding

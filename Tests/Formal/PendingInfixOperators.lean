import Lean
import ParserProofs.Runtime.FrontendOperatorsRuntime

set_option warningAsError true

namespace PendingInfixOperators

open TypeArguments.FFI

inductive Sample where
  | identifier | backtickedIdentifier | literal | plus | openParen | closeParen
  | dot | questionDot | doubleColon | at | label | thisKeyword | ifKeyword
  | lessThan | greaterThan | isKeyword | inKeyword | bangBang
  deriving DecidableEq, Repr

def Sample.source : Sample → String
  | .identifier => "a"
  | .backtickedIdentifier => "`a`"
  | .literal => "1"
  | .plus => "+"
  | .openParen => "("
  | .closeParen => ")"
  | .dot => "."
  | .questionDot => "?."
  | .doubleColon => "::"
  | .at => "@"
  | .label => "private"
  | .thisKeyword => "this"
  | .ifKeyword => "if"
  | .lessThan => "<"
  | .greaterThan => ">"
  | .isKeyword => "is"
  | .inKeyword => "in"
  | .bangBang => "!!"

def Sample.token : Sample → LexToken
  | .identifier => { kind := .identifier, identifierLike := true }
  | .backtickedIdentifier => { kind := .backtickedIdentifier, identifierLike := true }
  | .literal => { kind := .literal }
  | .plus => { kind := .plus }
  | .openParen => { kind := .openParen }
  | .closeParen => { kind := .closeParen }
  | .dot => { kind := .dot }
  | .questionDot => { kind := .questionDot }
  | .doubleColon => { kind := .doubleColon }
  | .at => { kind := .at }
  | .label => { kind := .modifier, identifierLike := true }
  | .thisKeyword => { kind := .thisKeyword }
  | .ifKeyword => { kind := .ifKeyword }
  | .lessThan => { kind := .openAngle }
  | .greaterThan => { kind := .closeAngle }
  | .isKeyword => { kind := .isKeyword }
  | .inKeyword => { kind := .varianceIn }
  | .bangBang => { kind := .bangBang }

def inputOf (tokens : List Sample) : Input :=
  let reversed := tokens.reverse
  ⟨tokens.length, fun index => (reversed[index]?).map Sample.token |>.getD {}⟩

def alphabet : List Sample := [Sample.identifier, .literal, .plus, .openParen, .closeParen]

def allOfLength : Nat → List (List Sample)
  | 0 => [[]]
  | n + 1 => alphabet.flatMap fun token => (allOfLength n).map (token :: ·)

def fivePower : Nat → Nat
  | 0 => 1
  | length + 1 => fivePower length * 5

theorem allOfLengthHasPowerCount (length : Nat) : (allOfLength length).length = fivePower length := by
  induction length with
  | zero => rfl
  | succ length ih =>
    simp [allOfLength, alphabet, ih, fivePower]
    omega

abbrev Case := String × List Sample

def additionalCases : List Case :=
  [("a or", [.identifier, .identifier]),
   ("a or b", [.identifier, .identifier, .identifier]),
   ("`a` or", [.backtickedIdentifier, .identifier]),
   ("a.b", [.identifier, .dot, .identifier]),
   ("a?.b", [.identifier, .questionDot, .identifier]),
   ("A::b", [.identifier, .doubleColon, .identifier]),
   ("a.b or", [.identifier, .dot, .identifier, .identifier]),
   ("a?.b or", [.identifier, .questionDot, .identifier, .identifier]),
   ("A::b or", [.identifier, .doubleColon, .identifier, .identifier]),
   ("a@private or", [.identifier, .at, .label, .identifier]),
   ("this@private or", [.thisKeyword, .at, .label, .identifier]),
   ("f() or", [.identifier, .openParen, .closeParen, .identifier]),
   ("(a) or", [.openParen, .identifier, .closeParen, .identifier]),
   ("a or (b)", [.identifier, .identifier, .openParen, .identifier, .closeParen]),
   ("a or (b + c)", [.identifier, .identifier, .openParen, .identifier, .plus, .identifier, .closeParen]),
   ("if (a) a or", [.ifKeyword, .openParen, .identifier, .closeParen, .identifier, .identifier])]

def generatedCases : List Case :=
  (List.range 5).flatMap fun length =>
    (allOfLength length).map fun tokens =>
      (String.intercalate " " (tokens.map Sample.source), tokens)

theorem generatedCasesHave781Cases : generatedCases.length = 781 := by
  simp only [generatedCases, List.length_flatMap, List.length_map, allOfLengthHasPowerCount]
  decide

def resultJson (source : String) (tokens : List Sample) : Lean.Json :=
  let result := scanPendingInfixOperator (inputOf tokens)
  Lean.Json.mkObj
    [("source", Lean.toJson source), ("tokenCount", Lean.toJson tokens.length),
     ("accepted", Lean.toJson result.accepted), ("stop", Lean.toJson result.stop)]

def oracle : List Lean.Json :=
  (generatedCases ++ additionalCases).map fun (source, tokens) => resultJson source tokens

theorem generatedOracleHas797Cases :
    (generatedCases ++ additionalCases).length = 797 := by
  rw [List.length_append, generatedCasesHave781Cases]
  rfl

end PendingInfixOperators

def main : IO Unit :=
  IO.println (Lean.Json.arr PendingInfixOperators.oracle.toArray).compress

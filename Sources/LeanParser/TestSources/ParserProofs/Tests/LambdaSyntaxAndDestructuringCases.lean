import ParserProofs.FrontendExpressionsClosures
import ParserProofs.LambdaAndDestructuring
import ParserProofs.LambdaParameters
import ParserProofs.Runtime.TypeSAMSubtypeRuntime

section

/- Original test module: LambdaSyntax. -/

section


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.LambdaArrowSelection.Tests

open TypeArguments.FFI
open ParserProofs.LambdaArrowSelection

def inputFromKinds (kinds : List Kind) : Input :=
  { count := kinds.length
    read := fun index => { kind := kinds[index]?.getD .eof } }

def validAt (indices : List Nat) (index : Nat) : Bool :=
  indices.contains index

theorem nestedArrowIsNotScannedAsCandidate :
    scanLambdaArrowCandidates
      (inputFromKinds [.identifier, .openParen, .identifier, .arrow, .closeParen, .arrow, .identifier])
      = [5] := by
  decide

theorem laterValidLambdaArrowWins :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .arrow, .identifier, .asKeyword, .openParen, .identifier,
        .closeParen, .arrow, .identifier])
      (validAt [1]) = some 1 := by
  decide

theorem invalidLaterCastArrowDoesNotWin :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .arrow, .identifier, .asKeyword, .identifier,
        .arrow, .identifier])
      (validAt [1]) = some 1 := by
  decide

theorem bodyCastArrowIsRejectedWhenHeadIsInvalid :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .asKeyword, .identifier, .arrow, .identifier])
      (validAt []) = none := by
  decide

theorem functionTypeParameterPrefixCanUseLaterArrow :
    lambdaArrowIndex
      (inputFromKinds [.identifier, .colon, .identifier, .dot, .openParen, .closeParen,
        .arrow, .identifier, .arrow, .identifier])
      (validAt [8]) = some 8 := by
  decide

end ParserProofs.LambdaArrowSelection.Tests
end

section
namespace ParserProofs.Tests.LambdaParamSegment

open ParserProofs.LambdaParamSegment

private def name : LPSToken := ⟨.other, true⟩
private def comma : LPSToken := ⟨.comma, false⟩
private def assign : LPSToken := ⟨.assign, false⟩
private def valKw : LPSToken := ⟨.valKw, false⟩
private def lparen : LPSToken := ⟨.lparen, false⟩
private def rparen : LPSToken := ⟨.rparen, false⟩
private def colon : LPSToken := ⟨.colon, false⟩
private def atTok : LPSToken := ⟨.at, false⟩
private def ty : LPSToken := ⟨.other, true⟩

private def noAnnotations : LPSOracles := { annotationEnd := fun _ _ => none }

private def scan (tokens : List LPSToken) (oracles : LPSOracles := noAnnotations) : LPSScan :=
  lpsScanSegmentTop tokens oracles

-- A bare name is valid and yields no type ranges.

example : scan [name] = ⟨true, []⟩ := by decide

-- A typed name yields the type range after the colon.

example : scan [name, colon, ty] = ⟨true, [(2, 3)]⟩ := by decide

example : scan [name, colon, ty, ty, ty] = ⟨true, [(2, 5)]⟩ := by decide

-- A colon with a missing type is rejected.

example : scan [name, colon] = ⟨false, []⟩ := by decide

-- A segment that is only a colon or empty is rejected.

example : scan [colon, ty] = ⟨false, []⟩ := by decide

example : scan [] = ⟨false, []⟩ := by decide

-- Trailing tokens after the name must start with a colon.

example : scan [name, name] = ⟨false, []⟩ := by decide

-- A nested destructuring group scans its entries; inner type ranges are
-- offset into the outer coordinate frame.

example : scan [lparen, name, comma, name, rparen] = ⟨true, []⟩ := by decide

example : scan [lparen, name, colon, ty, comma, name, rparen] = ⟨true, [(3, 4)]⟩ := by
  decide

-- val/var consistency inside nested groups.

example : scan [lparen, valKw, name, comma, name, rparen] = ⟨false, []⟩ := by decide

example : scan [lparen, valKw, name, comma, valKw, name, rparen] = ⟨true, []⟩ := by decide

-- An unterminated group is rejected.

example : scan [lparen, name] = ⟨false, []⟩ := by decide

-- An assignment in an entry requires the full form and one property.

example : scan [lparen, valKw, name, assign, name, rparen] = ⟨true, []⟩ := by decide

example : scan [lparen, name, assign, name, rparen] = ⟨false, []⟩ := by decide

-- Annotations are skipped through the oracle; a failing oracle leaves the `@`
-- in place and the segment is rejected.

private def swallowOneEnd (_tokens : List LPSToken) (idx : Nat) : Option Nat :=
  if idx == 0 then some 2 else none

private def swallowOne : LPSOracles := { annotationEnd := swallowOneEnd }

example : scan [atTok, name, name] noAnnotations = ⟨false, []⟩ := by decide

example : scan [atTok, name, name] swallowOne = ⟨true, []⟩ := by decide

-- Type ranges accumulate across nested entries in order.

example : scan [lparen, name, colon, ty, comma, name, colon, ty, rparen, colon, ty] =
    ⟨true, [(3, 4), (7, 8), (10, 11)]⟩ := by decide

end ParserProofs.Tests.LambdaParamSegment
end

end

section

namespace ParserProofs.Tests.LambdaParameterRanges

open TypeArguments.FFI

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := (kinds[index]?).getD .eof }⟩

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) true =
    [(0, 0), (1, 2), (3, 3), (4, 4)] := by
  decide

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) false =
    [(1, 2)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.identifier, .colon, .identifier, .openAngle, .identifier, .comma,
      .identifier, .closeAngle, .comma, .identifier]) true = [(0, 8), (9, 10)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.openParen, .identifier, .comma, .identifier, .closeParen, .comma,
      .identifier]) true = [(0, 5), (6, 7)] := by
  decide

end ParserProofs.Tests.LambdaParameterRanges

end

section

namespace ParserProofs.Tests.LambdaDestructuring

open ParserProofs.LambdaDestructuring

private def name : LDToken := ⟨.other, true⟩
private def comma : LDToken := ⟨.comma, false⟩
private def assign : LDToken := ⟨.assign, false⟩
private def valKw : LDToken := ⟨.valKw, false⟩
private def varKw : LDToken := ⟨.varKw, false⟩
private def lparen : LDToken := ⟨.lparen, false⟩
private def rparen : LDToken := ⟨.rparen, false⟩
private def colon : LDToken := ⟨.colon, false⟩
private def ty : LDToken := ⟨.other, true⟩

private def noOracles : LDOracles := {
  annotationEnd := fun _ _ => none
  typeWellFormed := fun _ _ _ => false
}

private def allTypes : LDOracles := {
  annotationEnd := fun _ _ => none
  typeWellFormed := fun _ _ _ => true
}

private def entries (tokens : List LDToken) (oracles : LDOracles := noOracles) : Bool :=
  ldIsEntries tokens oracles (2 * (tokens.length + 2))

-- Range splitting behavior.

example : LambdaTokenScan.entryRanges [name, comma, name] = [(0, 1), (2, 3)] := by decide

-- A trailing comma yields no final empty entry.

example : LambdaTokenScan.entryRanges [name, comma] = [(0, 1)] := by decide

example : LambdaTokenScan.entryRanges [name, comma, name, comma] = [(0, 1), (2, 3)] := by decide

-- A comma nested inside brackets is not a split point.

example : LambdaTokenScan.entryRanges [name, lparen, comma, rparen, comma, name] = [(0, 4), (5, 6)] := by decide

-- Entry validity: bare names are valid entries.

example : entries [name] = true := by decide

example : entries [name, comma, name] = true := by decide

-- val/var full forms are valid when consistent.

example : entries [valKw, name, comma, varKw, name] = true := by decide

-- Mixing full form and bare form is invalid.

example : entries [valKw, name, comma, name] = false := by decide

example : entries [name, comma, varKw, name] = false := by decide

-- Empty entries (leading comma, doubled comma) are invalid.

example : entries [comma, name] = false := by decide

example : entries [name, comma, comma, name] = false := by decide

-- A lone trailing comma after a valid entry stays valid (matches the Swift scanner,
-- which never validates a final empty segment).

example : entries [name, comma] = true := by decide

example : entries [valKw, name, comma] = true := by decide

-- `=` at top level requires the full form and exactly one property after it.

example : entries [valKw, name, assign, name] = true := by decide

example : entries [name, assign, name] = false := by decide

example : entries [valKw, name, assign, name, name] = false := by decide

example : entries [valKw, name, assign] = false := by decide


-- Type segments use the oracle lazily: without oracle approval the typed entry
-- is invalid, with approval it is valid.

example : entries [name, colon, ty] noOracles = false := by decide

example : entries [name, colon, ty] allTypes = true := by decide

-- Parse results: names, mutability, properties.

example : ldParseEntries [name, comma, varKw, name] =
    [⟨0, false, false, none⟩, ⟨3, true, true, none⟩] := by decide

example : ldParseEntries [valKw, name, assign, name] =
    [⟨1, true, false, some 3⟩] := by decide

example : ldMutableFlags (ldParseEntries [name, comma, name]) = [] := by decide

example : ldMutableFlags (ldParseEntries [varKw, name, comma, valKw, name]) = [true, false] := by
  decide

-- Range sanity, verified exhaustively for every token sequence up to length 4
-- over the structural alphabet: ranges stay in bounds, ordered, non-overlapping.

private def alphabet : List LDToken :=
  [name, comma, assign, valKw, varKw, lparen, rparen]

private def sequences : Nat → List (List LDToken)
  | 0 => [[]]
  | n + 1 => (sequences n).flatMap fun rest => alphabet.map fun tok => tok :: rest

private def rangesSane (tokens : List LDToken) : Bool :=
  let ranges := LambdaTokenScan.entryRanges tokens
  ranges.all (fun range => range.1 ≤ range.2 && range.2 ≤ tokens.length) &&
    (ranges.zip ranges.tail).all (fun pair => pair.1.2 ≤ pair.2.1)

theorem rangesSaneExhaustiveSmall :
    [1, 2, 3, 4].all (fun n => (sequences n).all rangesSane) = true := by decide +kernel

end ParserProofs.Tests.LambdaDestructuring

end

section

namespace ParserProofs.Tests.LambdaDestructuringClose

open ParserProofs.LambdaDestructuringClose
open ParserProofs.LocalDestructuring

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => (kinds[index]?).getD .other⟩

example : closeIndex (inputFromKinds [.openParen, .closeParen]) = some 1 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen, .closeParen]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openBracket, .openBracket, .closeBracket, .closeBracket]) = some 3 := by decide
example : closeIndex (inputFromKinds [.openParen, .openParen, .closeParen]) = none := by decide
example : closeIndex (inputFromKinds [.openParen, .openBracket, .closeParen]) = some 2 := by decide
example : closeIndex (inputFromKinds [.other, .closeParen]) = none := by decide

end ParserProofs.Tests.LambdaDestructuringClose

end

section

namespace ParserProofs.Tests

open ParserProofs

def other : Nat := 0
def semi : Nat := 1
def elseKw : Nat := 2
def ifKw : Nat := 3
def nl : Nat := 256       -- newline flag
def cont : Nat := 512     -- continuation oracle

-- Single statement, no splits: one range covering everything.
example : lbScan [other, other, other] = [(0, 3)] := by decide

-- Semicolon split: `a; b` → two ranges.
example : lbScan [other, semi, other] = [(0, 1), (2, 3)] := by decide

-- Newline split without continuation.
example : lbScan [other, other + nl, other] = [(0, 1), (1, 3)] := by decide

-- Newline with continuation oracle: no split.
example : lbScan [other, other + nl + cont, other] = [(0, 3)] := by decide

-- Empty statements collapse: `a;;b` → two ranges, empties skipped.
example : lbScan [other, semi, semi, other] = [(0, 1), (3, 4)] := by decide

-- Newline at the very first token does not emit an empty leading range.
example : lbScan [other + nl, other] = [(0, 2)] := by decide

-- Nested parens suppress both split kinds: `a(b;c)` — semicolon inside
-- parens must not split.
example : lbScan [other, 4, other, semi, other, 5] = [(0, 6)] := by decide

-- Braces suppress newline splits inside.
example : lbScan [other, 8, other, other + nl, other, 9] = [(0, 6)] := by decide

-- `if … ; else` keeps the else with the if: no split at the semicolon.
-- tokens: if a ; else b → single range.
example : lbScan [ifKw, other, semi, elseKw, other] = [(0, 5)] := by decide

-- Newline before `else` with unpaired if: no split.
example : lbScan [ifKw, other, elseKw + nl, other] = [(0, 4)] := by decide

-- Newline before `else` without an unpaired if DOES split.
example : lbScan [other, elseKw + nl, other] = [(0, 1), (1, 3)] := by decide

-- After the else is consumed the if count is paired: a later newline splits.
-- if a else b \n c → the newline token c splits after `b`.
example : lbScan [ifKw, other, elseKw, other, other + nl] = [(0, 4), (4, 5)] := by decide

-- Trailing newline token: the final flush covers the remaining group.
example : lbScan [other, other + nl] = [(0, 1), (1, 2)] := by decide

-- Semicolon resets the if count: `if a; b else` — after the split the else
-- no longer belongs to the if. Hmm — actually `;` followed by non-else
-- splits; the else later splits normally.
example : lbScan [ifKw, other, semi, other, elseKw + nl, other] =
    [(0, 2), (3, 4), (4, 6)] := by decide

end ParserProofs.Tests

end

end

section

/- Original test module: LambdaParameterAndDestructuringCases. -/

section

/-! ## EmptyLambdaParamType -/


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
#guard usesImplicitIt #[itNode] == true

-- An implicit nested lambda shadows the outer parameter.
#guard usesImplicitIt #[implicitLambda 1, itNode] == false

-- An explicit parameter named `it` also shadows the outer parameter.
#guard usesImplicitIt #[explicitItLambda 1, itNode] == false

-- An explicit parameter with another name does not shadow the outer `it`.
#guard usesImplicitIt #[explicitOtherLambda 1, itNode] == true

-- A non-`it` reference is ignored even when reachable.
#guard usesImplicitIt #[explicitOtherLambda 1, otherNameNode] == false

-- Cycles terminate and still report a reachable use exactly once semantically.
#guard usesImplicitIt #[⟨kindBlockExpr, 0, [0, 1]⟩, itNode] == true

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

end

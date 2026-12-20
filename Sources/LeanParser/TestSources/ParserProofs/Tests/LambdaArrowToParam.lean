import ParserProofs.LambdaParameters

set_option warningAsError true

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

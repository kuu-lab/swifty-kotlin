import ParserProofs.LambdaParamSegment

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

example : scan [name] = ⟨true, []⟩ := by native_decide

-- A typed name yields the type range after the colon.

example : scan [name, colon, ty] = ⟨true, [(2, 3)]⟩ := by native_decide

example : scan [name, colon, ty, ty, ty] = ⟨true, [(2, 5)]⟩ := by native_decide

-- A colon with a missing type is rejected.

example : scan [name, colon] = ⟨false, []⟩ := by native_decide

-- A segment that is only a colon or empty is rejected.

example : scan [colon, ty] = ⟨false, []⟩ := by native_decide

example : scan [] = ⟨false, []⟩ := by native_decide

-- Trailing tokens after the name must start with a colon.

example : scan [name, name] = ⟨false, []⟩ := by native_decide

-- A nested destructuring group scans its entries; inner type ranges are
-- offset into the outer coordinate frame.

example : scan [lparen, name, comma, name, rparen] = ⟨true, []⟩ := by native_decide

example : scan [lparen, name, colon, ty, comma, name, rparen] = ⟨true, [(3, 4)]⟩ := by
  native_decide

-- val/var consistency inside nested groups.

example : scan [lparen, valKw, name, comma, name, rparen] = ⟨false, []⟩ := by native_decide

example : scan [lparen, valKw, name, comma, valKw, name, rparen] = ⟨true, []⟩ := by native_decide

-- An unterminated group is rejected.

example : scan [lparen, name] = ⟨false, []⟩ := by native_decide

-- An assignment in an entry requires the full form and one property.

example : scan [lparen, valKw, name, assign, name, rparen] = ⟨true, []⟩ := by native_decide

example : scan [lparen, name, assign, name, rparen] = ⟨false, []⟩ := by native_decide

-- Annotations are skipped through the oracle; a failing oracle leaves the `@`
-- in place and the segment is rejected.

private def swallowOneEnd (_tokens : List LPSToken) (idx : Nat) : Option Nat :=
  if idx == 0 then some 2 else none

private def swallowOne : LPSOracles := { annotationEnd := swallowOneEnd }

example : scan [atTok, name, name] noAnnotations = ⟨false, []⟩ := by native_decide

example : scan [atTok, name, name] swallowOne = ⟨true, []⟩ := by native_decide

-- Type ranges accumulate across nested entries in order.

example : scan [lparen, name, colon, ty, comma, name, colon, ty, rparen, colon, ty] =
    ⟨true, [(3, 4), (7, 8), (10, 11)]⟩ := by native_decide

end ParserProofs.Tests.LambdaParamSegment

/-
Tests for the serializer property selection: eligibility filtering with
order preservation and the SerialName shaping rules.
-/
import ParserProofs.SerializerProperties

namespace ParserProofs.Tests

open ParserProofs

def ws (s : List Nat) : List Nat := s

-- shaping: plain names pass through
example : spShape [110, 97, 109, 101] = some [110, 97, 109, 101] := by native_decide
-- whitespace trimmed (space/tab/newline/CR)
example : spShape [32, 9, 97, 10, 13] = some [97] := by native_decide
-- value= removed anywhere, repeatedly
example : spShape [118, 97, 108, 117, 101, 61, 34, 120, 34] = some [120] := by native_decide
-- quoted strings are unquoted
example : spShape [34, 104, 105, 34] = some [104, 105] := by native_decide
-- lone quote is not unquoted
example : spShape [34, 97] = some [34, 97] := by native_decide
-- empty after shaping yields none
example : spShape [] = none := by native_decide
example : spShape [32, 32] = none := by native_decide
example : spShape [34, 34] = some [] := by native_decide
-- value= inside a larger token is also removed (replacingOccurrences semantics)
example : spShape [97, 118, 97, 108, 117, 101, 61, 98] = some [97, 98] := by native_decide

-- selection: first argument wins even when later ones exist
example : spSelectName 7 [[34, 120, 34], [34, 121, 34]] = Sum.inl [120] := by native_decide
-- empty-shaped argument keeps the property name rather than trying later args
example : spSelectName 7 [[32], [34, 121, 34]] = Sum.inr 7 := by native_decide
example : spSelectName 7 [] = Sum.inr 7 := by native_decide

-- scanning: ineligible children dropped, order preserved
example : spScan [⟨true, 1, []⟩, ⟨false, 2, []⟩, ⟨true, 3, []⟩] =
    [⟨1, none⟩, ⟨3, none⟩] := by native_decide
example : spScan [⟨true, 1, [[34, 120, 34]]⟩] = [⟨1, some [120]⟩] := by native_decide
example : spScan [] = [] := by native_decide
-- eligibility false everywhere yields empty
example : spScan [⟨false, 1, []⟩, ⟨false, 2, []⟩] = [] := by native_decide
-- selection preserves input order even with mixed shaping
example : spScan [⟨true, 5, []⟩, ⟨true, 6, [[34, 97, 34]]⟩, ⟨true, 7, []⟩] =
    [⟨5, none⟩, ⟨6, some [97]⟩, ⟨7, none⟩] := by native_decide

end ParserProofs.Tests

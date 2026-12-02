import ParserProofs.NumericLiteralScan

namespace ParserProofs.Tests.NumericLiteralScan

open ParserProofs.NumericLiteralScan

private def inputOf (bytes : List Nat) : ByteInput :=
  ⟨bytes.length, fun i => bytes.getD i 0⟩

private def scan (bytes : List Nat) : NumericKind × Nat × List NumDiag :=
  scanNumericLiteral (inputOf bytes) 0 0

private def ascii (c : Char) : Nat := c.toNat

-- Concrete scans: suffix classification.

example : scan [ascii '4', ascii '2'] = (.intLiteral, 2, []) := by native_decide

example : scan [ascii '4', ascii '2', ascii 'L'] = (.longLiteral, 3, []) := by native_decide

example : scan [ascii '4', ascii '2', ascii 'l'] =
    (.longLiteral, 3, [{ code := 3, variant := 5, rangeStart := 2, rangeEnd := 3 }]) := by native_decide

example : scan [ascii '4', ascii '2', ascii 'u'] = (.uintLiteral, 3, []) := by native_decide

example : scan [ascii '4', ascii '2', ascii 'U', ascii 'L'] = (.ulongLiteral, 4, []) := by native_decide

example : scan [ascii '4', ascii '2', ascii 'u', ascii 'l'] =
    (.ulongLiteral, 4, [{ code := 3, variant := 3, rangeStart := 3, rangeEnd := 4 }]) := by native_decide

example : scan [ascii '4', ascii '.', ascii '5'] = (.doubleLiteral, 3, []) := by native_decide

example : scan [ascii '4', ascii '.', ascii '5', ascii 'f'] = (.floatLiteral, 4, []) := by native_decide

example : scan [ascii '1', ascii 'e', ascii '5'] = (.doubleLiteral, 3, []) := by native_decide

example : scan [ascii '1', ascii 'e', ascii '+', ascii '5'] = (.doubleLiteral, 4, []) := by native_decide

-- Prefixed literals.

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'F'] = (.intLiteral, 4, []) := by native_decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'F', ascii 'L'] = (.longLiteral, 5, []) := by native_decide

example : scan [ascii '0', ascii 'b', ascii '1', ascii '0', ascii '1'] = (.intLiteral, 5, []) := by native_decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'f'] =
    (.intLiteral, 4, []) := by native_decide

example : scan [ascii '0', ascii 'x', ascii '1', ascii 'G', ascii 'f'] = (.intLiteral, 3, []) := by native_decide

example : scan [ascii '0', ascii 'b', ascii '1', ascii '0', ascii '1', ascii 'f'] =
    (.floatLiteral, 6, [{ code := 3, variant := 6, rangeStart := 5, rangeEnd := 6 }]) := by native_decide

example : scan [ascii '0', ascii 'o', ascii '1', ascii '7'] =
    (.intLiteral, 4, [{ code := 3, variant := 11, rangeStart := 0, rangeEnd := 2 }]) := by native_decide

-- Diagnostics.

example : scan [ascii '0', ascii '0', ascii '7'] =
    (.intLiteral, 3, [{ code := 5, variant := 1, rangeStart := 0, rangeEnd := 3 }]) := by native_decide

example : scan [ascii '1', ascii '_', ascii '0', ascii '0', ascii '0'] = (.intLiteral, 5, []) := by native_decide

example : scan [ascii '1', ascii '_'] =
    (.intLiteral, 2, [{ code := 6, variant := 10, rangeStart := 1, rangeEnd := 2 }]) := by native_decide

example : scan [ascii '2', ascii '.', ascii '5', ascii 'u'] =
    (.uintLiteral, 4, [{ code := 3, variant := 2, rangeStart := 3, rangeEnd := 4 }]) := by native_decide

example : scan [ascii '5', ascii 'd'] =
    (.doubleLiteral, 2, [{ code := 3, variant := 7, rangeStart := 1, rangeEnd := 2 }]) := by native_decide

example : scan [ascii '1', ascii 'e'] =
    (.doubleLiteral, 2, [{ code := 3, variant := 9, rangeStart := 0, rangeEnd := 2 }]) := by native_decide

-- A dot not followed by a digit is not part of the literal.

example : scan [ascii '4', ascii '.'] = (.intLiteral, 1, []) := by native_decide

end ParserProofs.Tests.NumericLiteralScan

import ParserProofs.InlineAccessorScan

namespace ParserProofs.Tests

open ParserProofs

-- `val x: Int` then `get() = ...` — tokens: valVar(18) name colon type,
-- get(1) lParen(5) rParen(6) assign(8).
def simpleGetter : List Nat := [18, 0, 7, 0, 1, 5, 6, 8, 0]

-- get at index 5 (1-based).
example : iaScan simpleGetter false = 5 := by native_decide

-- Dotted get is not an accessor.
example : iaScan [18, 0, 7, 0, 3, 1, 5, 6, 8] false = 0 := by native_decide

-- questionDot get is not an accessor.
example : iaScan [18, 0, 7, 0, 4, 1, 5, 6, 8] false = 0 := by native_decide

-- get without following lParen is skipped.
example : iaScan [18, 0, 7, 0, 1, 0, 8] false = 0 := by native_decide

-- Balanced parens with nesting: get(()) = .
example : iaScan [18, 0, 7, 0, 1, 5, 5, 6, 6, 8] false = 5 := by native_decide

-- Unbalanced parens: candidate rejected.
example : iaScan [18, 0, 7, 0, 1, 5, 8] false = 0 := by native_decide

-- Brace body start.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 9] false = 5 := by native_decide

-- Return type annotation: get(): Int = .
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 8] false = 5 := by native_decide

-- Return type with generic depth: get(): Map<K, V> = — angle brackets do
-- not affect the top-level test but the tokens are consumed.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 12, 0, 13, 0, 8] false = 5 := by native_decide

-- Type scan stops at top-level assign, leaving it unconsumed.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 8, 0] false = 5 := by native_decide

-- EOF after close paren without body: not found unless sibling.
example : iaScan [18, 0, 7, 0, 1, 5, 6] false = 0 := by native_decide
example : iaScan [18, 0, 7, 0, 1, 5, 6] true = 5 := by native_decide

-- Bare default setter with typed property: val x: T set;
-- tokens: valVar name colon type set semicolon — setter at index 5.
example : iaScan [18, 0, 7, 0, 2, 11] false = 5 := by native_decide

-- Bare setter at end without semicolon.
example : iaScan [18, 0, 7, 0, 2] false = 5 := by native_decide

-- Bare setter rejected without a type annotation.
example : iaScan [18, 0, 2, 11] false = 0 := by native_decide

-- Bare setter rejected when assign appears before it.
example : iaScan [18, 0, 7, 0, 8, 0, 2, 11] false = 0 := by native_decide

-- `by` before the setter invalidates the bare form.
example : iaScan [18, 0, 7, 0, 19, 0, 2, 11] false = 0 := by native_decide

-- A non-bare set falls through to the paren case: set(v) { }.
example : iaScan [18, 0, 7, 0, 2, 5, 0, 6, 9] false = 5 := by native_decide

-- Later candidate wins when the earlier one is malformed.
example : iaScan [18, 0, 7, 0, 1, 0, 1, 5, 6, 8] false = 7 := by native_decide

-- val/var inside resets the bare-setter state (depth-blind).
example : iaScan [18, 0, 7, 0, 18, 2, 11] false = 0 := by native_decide

end ParserProofs.Tests

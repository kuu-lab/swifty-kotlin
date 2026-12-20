import ParserProofs.InlineAnalysis

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests

open ParserProofs

-- `val x: Int` then `get() = ...` — tokens: valVar(18) name colon type,
-- get(1) lParen(5) rParen(6) assign(8).
def simpleGetter : List Nat := [18, 0, 7, 0, 1, 5, 6, 8, 0]

-- get at index 5 (1-based).
example : iaScan simpleGetter false = 5 := by decide

-- Dotted get is not an accessor.
example : iaScan [18, 0, 7, 0, 3, 1, 5, 6, 8] false = 0 := by decide

-- questionDot get is not an accessor.
example : iaScan [18, 0, 7, 0, 4, 1, 5, 6, 8] false = 0 := by decide

-- get without following lParen is skipped.
example : iaScan [18, 0, 7, 0, 1, 0, 8] false = 0 := by decide

-- Balanced parens with nesting: get(()) = .
example : iaScan [18, 0, 7, 0, 1, 5, 5, 6, 6, 8] false = 5 := by decide

-- Unbalanced parens: candidate rejected.
example : iaScan [18, 0, 7, 0, 1, 5, 8] false = 0 := by decide

-- Brace body start.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 9] false = 5 := by decide

-- Return type annotation: get(): Int = .
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 8] false = 5 := by decide

-- Return type with generic depth: get(): Map<K, V> = — angle brackets do
-- not affect the top-level test but the tokens are consumed.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 12, 0, 13, 0, 8] false = 5 := by decide

-- Type scan stops at top-level assign, leaving it unconsumed.
example : iaScan [18, 0, 7, 0, 1, 5, 6, 7, 0, 8, 0] false = 5 := by decide

-- EOF after close paren without body: not found unless sibling.
example : iaScan [18, 0, 7, 0, 1, 5, 6] false = 0 := by decide
example : iaScan [18, 0, 7, 0, 1, 5, 6] true = 5 := by decide

-- Bare default setter with typed property: val x: T set;
-- tokens: valVar name colon type set semicolon — setter at index 5.
example : iaScan [18, 0, 7, 0, 2, 11] false = 5 := by decide

-- Bare setter at end without semicolon.
example : iaScan [18, 0, 7, 0, 2] false = 5 := by decide

-- Bare setter rejected without a type annotation.
example : iaScan [18, 0, 2, 11] false = 0 := by decide

-- Bare setter rejected when assign appears before it.
example : iaScan [18, 0, 7, 0, 8, 0, 2, 11] false = 0 := by decide

-- `by` before the setter invalidates the bare form.
example : iaScan [18, 0, 7, 0, 19, 0, 2, 11] false = 0 := by decide

-- A non-bare set falls through to the paren case: set(v) { }.
example : iaScan [18, 0, 7, 0, 2, 5, 0, 6, 9] false = 5 := by decide

-- Later candidate wins when the earlier one is malformed.
example : iaScan [18, 0, 7, 0, 1, 0, 1, 5, 6, 8] false = 7 := by decide

-- val/var inside resets the bare-setter state (depth-blind).
example : iaScan [18, 0, 7, 0, 18, 2, 11] false = 0 := by decide

end ParserProofs.Tests
end

section
namespace ParserProofs.Tests.InlineCalleeInstructionFacts

open ParserProofs.InlineCalleeInstructionFacts

#guard (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5, .mergeWrite 4])).contains 4
#guard !(mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5])).contains 4
#guard (scan 7 #[.returnUnit, .returnValue, .returnIfEqual]).inlineReturnCount == 3
#guard (scan 7 #[.returnValue]).hasValueReturn
#guard (scan 7 #[.returnIfEqual]).hasReturnIfEqual
#guard (scan 7 #[.nonLocalReturn 1 7]).bodyOwnsNonLocalReturn
#guard !(scan 7 #[.nonLocalReturn 1 8, .nonLocalReturn 2 7]).bodyOwnsNonLocalReturn

end ParserProofs.Tests.InlineCalleeInstructionFacts
end

section
namespace ParserProofs.Tests.InlineRecursiveCallees

open ParserProofs.InlineRecursiveCallees

-- Self recursion, mutual recursion, a caller of the cycle, and an independent
-- acyclic component: only the first three positions are recursive-reaching.
#guard ircRecursiveCallees #[[1], [0], [1], [4], []] == [0, 1, 2]
#guard ircRecursiveCallees #[[1], [2], []] == []
#guard ircRecursiveCallees #[[0]] == [0]
#guard ircRecursiveCallees #[] == []

end ParserProofs.Tests.InlineRecursiveCallees
end

section
namespace ParserProofs.InlineSnapshotScheduling

private def traceSchedule (roots : Array Symbol) (graph : Symbol → Array Dependency) :
    Array Symbol × Array Symbol :=
  (schedule (m := StateM (Array Symbol)) roots fun symbol => do
    modify (·.push symbol)
    return graph symbol).run #[]

private def diamond : Symbol → Array Dependency
  | 0 => #[(3, false), (1, false)]
  | 1 | 3 => #[(2, true)]
  | _ => #[]

theorem visitsDependenciesBeforeOtherRoots :
    traceSchedule #[0, 1, 3, 4] diamond = (#[3, 1, 0], #[0, 3, 2, 1, 4]) := by
  native_decide

private def cycles : Symbol → Array Dependency
  | 0 => #[(1, false)]
  | 1 => #[(0, false), (2, true), (2, false)]
  | 3 => #[(3, true)]
  | 4 => #[(5, false)]
  | 5 => #[(4, false)]
  | _ => #[]

theorem finishesCyclesAndPropagatesOnlyBodylessCalls :
    traceSchedule #[1, 0, 3, 4, 5] cycles = (#[0, 1, 3], #[1, 0, 2, 3, 4, 5]) := by
  native_decide

theorem emptyRootsDoNotReadDependencies :
    traceSchedule #[] cycles = (#[], #[]) := by
  native_decide

end ParserProofs.InlineSnapshotScheduling
end

import ParserProofs.InlineAnalysis

section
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

end

section
namespace ParserProofs

-- bit helpers
def x : Nat := 0
def elseW : Nat := 16
def cfW : Nat := 32
def commaW : Nat := 64
def semiW : Nat := 128
def stopW : Nat := 256
def nlW : Nat := 512
def nlSplitW : Nat := 512 + 1024
def lp : Nat := 1
def rp : Nat := 2
def lc : Nat := 5
def rc : Nat := 6
def tmpls : Nat := 7
def tmple : Nat := 8

def P0 : IBSParams := ⟨false, false, false, false⟩
def Pi : IBSParams := ⟨true, false, false, false⟩
def Pe : IBSParams := ⟨false, true, false, false⟩
def Pall : IBSParams := ⟨true, true, true, true⟩

-- EOF: consumes everything
#eval decide (ibsScan P0 [x, x] = 2)
#eval decide (ibsScan P0 [] = 0)

-- stop oracle at boundary: [x, stop] inBlock → 1
#eval decide (ibsScan Pi [x, stopW] = 1)

-- else stops only when flag set: Pe → 1, P0 → 2
#eval decide (ibsScan Pe [x, elseW] = 1)
#eval decide (ibsScan P0 [x, elseW] = 2)

-- catch/finally stops with flag
#eval decide (ibsScan Pall [x, cfW] = 1)
#eval decide (ibsScan Pi [x, cfW] = 2)

-- comma stops with flag
#eval decide (ibsScan Pall [x, commaW] = 1)

-- boundary inside parens is consumed: [lp, elseW, rp, elseW] Pe → 3
#eval decide (ibsScan Pe [lp, elseW, rp, elseW] = 3)

-- boundary inside template is consumed: [x, tmpls, elseW, tmple, elseW] Pe → 4
#eval decide (ibsScan Pe [x, tmpls, elseW, tmple, elseW] = 4)

-- semicolon at boundary stops after consuming: [x, semi, x] → 2
#eval decide (ibsScan P0 [x, semiW, x] = 2)

-- semicolon inside parens does not stop: [lp, semi, rp, x] → 4
#eval decide (ibsScan P0 [lp, semiW, rp, x] = 4)

-- inBlock newline-split stops at boundary when body non-empty
#eval decide (ibsScan Pi [x, nlSplitW] = 1)

-- newline-split does not stop when !inBlock (uses continuation logic instead):
-- [x, nlSplit] with P0: newline bit set, no continuation → stops after x at 1
#eval decide (ibsScan P0 [x, nlSplitW] = 1)

-- !inBlock newline with continuation symbol continues:
-- contSym bit = 2048; [x, nl+contSym] → consumes both → 2
#eval decide (ibsScan P0 [x, 512 + 2048] = 2)

-- !inBlock newline while still grouped continues:
-- [lp, xnl?] — simpler: [lp, x, nlplain, rp, x] — newline inside parens ignored
#eval decide (ibsScan P0 [lp, x, 512, rp, x] = 5)

-- pending infix continues: [x, nl+pendinfix] pendInfix bit=16384 → 2
#eval decide (ibsScan P0 [x, 512 + 16384] = 2)

-- newline without continuation breaks: [x, nl, x] P0 → 1
#eval decide (ibsScan P0 [x, nlW, x] = 1)

-- ctxClause && anonFun suppresses the inBlock newline-split stop:
-- ctx=8192 anon=4096: [x, nlSplit+ctx+anon] Pi → continues → 2
#eval decide (ibsScan Pi [x, nlSplitW + 8192 + 4096] = 2)

-- ctx without anon does not suppress: [x, nlSplit+ctx] Pi → 1
#eval decide (ibsScan Pi [x, nlSplitW + 8192] = 1)

-- empty-body newline-split does not stop (nonEmpty false): first token nlSplit
-- inBlock: [nlSplit, x] → newline-split requires nonEmpty → consumes.
-- but !inBlock logic doesn't apply (Pi inBlock). → 2
#eval decide (ibsScan Pi [nlSplitW, x] = 2)

end ParserProofs

end

section
namespace ParserProofs.Tests.InlineCalleeInstructionFacts

open ParserProofs.InlineCalleeInstructionFacts

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5, .mergeWrite 4])).contains 4 = true := by
  native_decide

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5])).contains 4 = false := by
  native_decide

example : (scan 7 #[.returnUnit, .returnValue, .returnIfEqual]).inlineReturnCount = 3 := by
  decide

example : (scan 7 #[.returnValue]).hasValueReturn = true := by
  decide

example : (scan 7 #[.returnIfEqual]).hasReturnIfEqual = true := by
  decide

example : (scan 7 #[.nonLocalReturn 1 7]).bodyOwnsNonLocalReturn = true := by
  decide

example : (scan 7 #[.nonLocalReturn 1 8, .nonLocalReturn 2 7]).bodyOwnsNonLocalReturn = false := by
  decide

end ParserProofs.Tests.InlineCalleeInstructionFacts

end

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.InlineMandatoryExpansion

open ParserProofs.InlineMandatoryExpansion

private def input (hasKnown body declaredExists declaredMatches externalMatches : Bool)
    (candidateCount : Nat) (uniqueBody : Bool) : IMEInput :=
  { hasKnown := hasKnown, knownBodyless := body, declaredExists := declaredExists,
    declaredMatches := declaredMatches, externalMatches := externalMatches,
    candidateCount := candidateCount, uniqueCandidateBodyless := uniqueBody }

#guard imeDecide (input true false true true false 1 true) == false
#guard imeDecide (input true true true true false 0 false) == true
#guard imeDecide (input true true false false false 0 false) == true
#guard imeDecide (input true true true false true 0 false) == true
#guard imeDecide (input true true true false false 1 true) == true
#guard imeDecide (input true true true false false 1 false) == false
#guard imeDecide (input true true true false false 2 true) == false
#guard imeDecide (input false false false false false 1 true) == true
#guard imeDecide (input false false false false false 0 false) == false

end ParserProofs.Tests.InlineMandatoryExpansion
end

section
namespace ParserProofs.Tests.InlineMetadataDependencies

open ParserProofs.InlineMetadataDependencies

private def row (node : UInt64) : StateM (Array UInt64) (Array UInt64) := do
  modify (·.push node)
  return match node with
  | 0 => #[1]
  | 2 => #[0, 3, 4, 1]
  | 4 => #[2, 3]
  | 1 => #[5, 6]
  | 3 => #[1]
  | 5 => #[1, 5]
  | _ => #[]

example : (Id.run ((collectM #[0, 2, 0] row).run #[]) ==
    ([0, 2, 4, 6], #[2, 4, 0, 1, 6, 5, 3])) = true := by native_decide

example : (Id.run ((collectM #[] row).run #[]) == ([], #[])) = true := by native_decide

end ParserProofs.Tests.InlineMetadataDependencies
end

end

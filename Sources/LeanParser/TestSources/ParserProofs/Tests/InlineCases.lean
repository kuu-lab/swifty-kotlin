import ParserProofs.Runtime.InlineTypeSubstitution
import ParserProofs.Runtime.WordReader
import ParserProofs.ObjectAccessorScan
import ParserProofs.Runtime.ObjectAccessorPlanningRuntime
import ParserProofs.InlineAnalysis
import KIRProofs.InlineAndAliasLoweringPlans
import ParserProofs.Runtime.InlineLoweringRuntime
import Batteries.Tactic.OpenPrivate

section

/- Original module: InlineAccessorBodyBoundary. -/

namespace ParserProofs.Tests

open ParserProofs.InlineAccessorBodyBoundary

example : find [1, 5, 0, 6, 8, 0, 9, 2, 5, 0, 6, 7] = 8 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23, 7] = 1 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23, 8] = 1 := by decide
example : find [1, 5, 6, 21, 0, 22, 5, 7, 6, 23] = 0 := by decide
example : find [0, 24, 1, 5, 6, 8, 0, 9, 2, 5, 0, 6, 7] = 9 := by decide
example : find [0, 24, 2, 5, 0, 6, 8, 0, 9] = 0 := by decide
example : find [0, 5, 1, 5, 6, 8, 0, 9, 6, 2, 5, 0, 6, 7] = 10 := by decide
example : find [2, 5, 0, 5, 0, 6, 6, 7] = 1 := by decide
example : find [2, 5, 0, 5, 0, 6, 7] = 0 := by decide
example : find [1, 5, 6, 0] = 0 := by decide

example : ParserProofs.Runtime.InlineAccessorBodyBoundary.findFast
    #[1, 5, 0, 6, 8, 0, 9, 2, 5, 0, 6, 7] = 8 := by native_decide
example : ParserProofs.Runtime.InlineAccessorBodyBoundary.findFast
    #[2, 5, 22, 23, 6, 21, 0, 7] = 1 := by native_decide
example : ParserProofs.Runtime.InlineAccessorBodyBoundary.findFast
    #[2, 5, 22, 6, 21, 7] = 1 := by native_decide
example : ParserProofs.Runtime.InlineAccessorBodyBoundary.findFast
    #[2, 5, 0, 5, 0, 6, 7] = 0 := by native_decide

end ParserProofs.Tests

end


section

open ParserProofs.Runtime.InlineTypeSubstitution

-- A sparse variable domain is bounded by the decoded graph, not its declared range.
#guard (run ⟨#[3, 0xffffffffffffffff, 2, 0, 2, 1, 2,
    1, 0xfffffffffffffffe, 1, 2, 0]⟩).valid
#guard (run ⟨#[3, 0xffffffffffffffff, 2, 0, 2, 1, 2,
    1, 0xfffffffffffffffe, 1, 2, 0]⟩).pairs == #[2, 2, 0xfffffffffffffffe, 2]
#guard !(run ⟨#[0xffffffffffffffff, 0, 0]⟩).valid
#guard !(run ⟨#[0, 0, 0xffffffffffffffff]⟩).valid
#guard !(run ⟨#[1, 1, 0, 1, 1]⟩).valid

#guard (run ⟨#[0, 0, 0]⟩).valid
#guard (run ⟨#[2, 1, 1, 0, 1, 1, 0, 0]⟩).pairs == #[0, 1]
#guard !(run ⟨#[2, 1, 1, 0, 2, 1, 0, 0]⟩).valid
#guard (run ⟨#[1, 0, 0, 2, 77, 1, 0xffffffffffffffff]⟩).valid
#guard !(run ⟨#[1, 0, 0, 2, 77, 2, 0xffffffffffffffff]⟩).valid
#guard !(run ⟨#[0, 0, 0, 1]⟩).valid

end

section

section

namespace ParserProofs.Tests.WordReader

open ParserProofs.Runtime.WordReader

#guard decodeAll word #[42] == some 42
#guard decodeAll word #[] == none
#guard decodeAll word #[42, 0] == none
#guard decodeAll (index 3) #[2] == some 2
#guard decodeAll (index 3) #[3] == none
#guard decodeAll (counted word) #[0] == some []
#guard decodeAll (counted word) #[2, 99, 42] == some [99, 42]
#guard decodeAll (counted word) #[2, 99] == none
#guard decodeAll (counted word) #[1, 99, 42] == none
#guard decodeAll (counted word) #[0xffffffffffffffff] == none

end ParserProofs.Tests.WordReader

end

/- Original module: InlineAnalysisCases. -/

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

-- The colon and candidate setter cannot supply a type token.
example : iaScan [18, 0, 7, 2] false = 0 := by decide
example : iaScan [18, 0, 7, 2, 11] false = 0 := by decide
example : iaScan [18, 0, 7, 20, 2] false = 0 := by decide
-- Function type and contextual type named set remain valid.
example : iaScan [18, 0, 7, 5, 6, 0, 0, 2] false = 8 := by decide
example : iaScan [18, 0, 7, 2, 2] false = 5 := by decide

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
#guard decide (ibsScan P0 [x, x] = 2)
#guard decide (ibsScan P0 [] = 0)

-- stop oracle at boundary: [x, stop] inBlock → 1
#guard decide (ibsScan Pi [x, stopW] = 1)

-- else stops only when flag set: Pe → 1, P0 → 2
#guard decide (ibsScan Pe [x, elseW] = 1)
#guard decide (ibsScan P0 [x, elseW] = 2)

-- catch/finally stops with flag
#guard decide (ibsScan Pall [x, cfW] = 1)
#guard decide (ibsScan Pi [x, cfW] = 2)

-- comma stops with flag
#guard decide (ibsScan Pall [x, commaW] = 1)

-- boundary inside parens is consumed: [lp, elseW, rp, elseW] Pe → 3
#guard decide (ibsScan Pe [lp, elseW, rp, elseW] = 3)

-- boundary inside template is consumed: [x, tmpls, elseW, tmple, elseW] Pe → 4
#guard decide (ibsScan Pe [x, tmpls, elseW, tmple, elseW] = 4)

-- semicolon at boundary stops after consuming: [x, semi, x] → 2
#guard decide (ibsScan P0 [x, semiW, x] = 2)

-- semicolon inside parens does not stop: [lp, semi, rp, x] → 4
#guard decide (ibsScan P0 [lp, semiW, rp, x] = 4)

-- inBlock newline-split stops at boundary when body non-empty
#guard decide (ibsScan Pi [x, nlSplitW] = 1)

-- newline-split does not stop when !inBlock (uses continuation logic instead):
-- [x, nlSplit] with P0: newline bit set, no continuation → stops after x at 1
#guard decide (ibsScan P0 [x, nlSplitW] = 1)

-- !inBlock newline with continuation symbol continues:
-- contSym bit = 2048; [x, nl+contSym] → consumes both → 2
#guard decide (ibsScan P0 [x, 512 + 2048] = 2)

-- !inBlock newline while still grouped continues:
-- [lp, xnl?] — simpler: [lp, x, nlplain, rp, x] — newline inside parens ignored
#guard decide (ibsScan P0 [lp, x, 512, rp, x] = 5)

-- pending infix continues: [x, nl+pendinfix] pendInfix bit=16384 → 2
#guard decide (ibsScan P0 [x, 512 + 16384] = 2)

-- newline without continuation breaks: [x, nl, x] P0 → 1
#guard decide (ibsScan P0 [x, nlW, x] = 1)

-- ctxClause && anonFun suppresses the inBlock newline-split stop:
-- ctx=8192 anon=4096: [x, nlSplit+ctx+anon] Pi → continues → 2
#guard decide (ibsScan Pi [x, nlSplitW + 8192 + 4096] = 2)

-- ctx without anon does not suppress: [x, nlSplit+ctx] Pi → 1
#guard decide (ibsScan Pi [x, nlSplitW + 8192] = 1)

-- empty-body newline-split does not stop (nonEmpty false): first token nlSplit
-- inBlock: [nlSplit, x] → newline-split requires nonEmpty → consumes.
-- but !inBlock logic doesn't apply (Pi inBlock). → 2
#guard decide (ibsScan Pi [nlSplitW, x] = 2)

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

end

section

/- Original module: InlineCopyTargetTypeUpdate. -/

namespace ParserProofs.Tests.InlineCopyTargetTypeUpdate

open ParserProofs.InlineCopyTargetTypeUpdate

private def input (placeholder sourceUnit returnMatch targetExists targetTyped targetMatchesSource : Bool) : Input :=
  { isUnitPlaceholder := placeholder, sourceIsUnit := sourceUnit,
    sourceMatchesInlineReturn := returnMatch, targetHasExpression := targetExists,
    targetHasType := targetTyped,
    targetTypeMatchesSource := targetMatchesSource }

#guard decide (input true true true false false false) == .keep
#guard decide (input true false false false false false) == .rebindTarget
#guard decide (input true false false true false false) == .setTargetType
#guard decide (input true false false true true false) == .rebindTarget
#guard decide (input true false false true true true) == .rebindTarget
#guard decide (input false false true false false false) == .rebindTarget
#guard decide (input false false true true false false) == .setTargetType
#guard decide (input false false true true true false) == .rebindTarget
#guard decide (input false false true true true true) == .keep
#guard decide (input false false false false false false) == .keep

#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true true true false false false)).decision == 0
#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true false false true false false)).decision == 1
#guard (ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run
  (input true false false false false false)).decision == 2

end ParserProofs.Tests.InlineCopyTargetTypeUpdate

end

section

/- Original module: InlineLoweringExamples. -/

namespace ParserProofs.Tests.InlineLoweringExamples

open ParserProofs.InlineExprAliasResolution

example : resolve #[1, 2] 0 = 1 := by
  decide +kernel

-- A long acyclic chain ends at its terminal successor.
example : resolve #[1, 2, 3, 4, 5, 6, 7, 8, 9] 0 = 8 := by
  decide +kernel

-- A two-node cycle first revisits whichever node started the walk.
example : resolve #[1, 0] 0 = 0 := by
  decide +kernel

example : resolve #[1, 0] 1 = 1 := by
  decide +kernel

-- A tail enters a three-node cycle, whose first repeated member is the entry.
example : resolve #[1, 2, 3, 1, 4] 0 = 1 := by
  decide +kernel

example : resolve #[1, 2, 3, 1, 4] 2 = 2 := by
  decide +kernel

-- Guarded calls keep their local exception slot. A terminal rethrow,
-- even in nested cleanup, must be routed to the enclosing caller.
example :
    routeScan [.beginGuard, .callUnprotected, .beginGuard, .rethrow, .endGuard,
      .virtualUnprotected, .endGuard, .callUnprotected] 0 =
      [.pass, .pass, .pass, .routeRethrow, .pass, .pass, .pass, .routeCall] := by
  decide +kernel

end ParserProofs.Tests.InlineLoweringExamples

namespace ParserProofs.Tests.InlinePrimitiveInvokeResultsWire

open ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI

private def absent : UInt64 := 0xffffffffffffffff

#guard (run ⟨#[]⟩).valid == 1
#guard (run ⟨#[0]⟩).valid == 0
#guard (run ⟨#[5, 0, 0, absent, absent]⟩).valid == 0
#guard (run ⟨#[0, absent, 0, absent, absent]⟩).valid == 0
#guard (run ⟨#[0, 11, absent, absent, 42, 3, 12, 11, absent, absent]⟩).words == #[12, 42]
#guard (run ⟨#[3, 12, absent, absent, 42, 4, 12, absent, absent, absent]⟩).words.isEmpty

end ParserProofs.Tests.InlinePrimitiveInvokeResultsWire

end

section

/- Original module: InlineParameterRebinding. -/

namespace ParserProofs.Tests.InlineParameterRebinding

open ParserProofs.InlineParameterRebinding
open private recordWrite overwrite from KIRProofs.InlineAndAliasLoweringPlans

private def chain (length : Nat) : ExprMap := Id.run do
  let mut edges : ExprMap := {}
  for i in [:length] do
    edges := edges.insert (i + 1).toUInt64 i.toUInt64
  return edges

example : copySource (chain 17) 16 16 = 0 ∧ copySource (chain 17) 17 16 = 1 := by
  simp [chain, copySource, List.range', Std.HashMap.getElem_insert]

example : (scan #[.symbolRef 0 20, .copy 1 0, .copy 0 1]).contains 20 = false := by
  simp [scan, storageSymbols, step, copySource, recordWrite]

example : (scan #[.symbolRef 0 20, .copy 1 0, .label, .copy 0 1]).contains 20 = true := by
  simp [scan, storageSymbols, step, copySource, recordWrite]

example : (scan #[.symbolRef 0 20, .copy 1 0, .write 1, .copy 0 1]).contains 20 = true := by
  simp [scan, storageSymbols, step, copySource, recordWrite, overwrite]

example : (scan #[.symbolRef 0 20, .symbolRef 0 21]).contains 21 = true := by
  simp [scan, storageSymbols, step, recordWrite, overwrite]

end ParserProofs.Tests.InlineParameterRebinding

end

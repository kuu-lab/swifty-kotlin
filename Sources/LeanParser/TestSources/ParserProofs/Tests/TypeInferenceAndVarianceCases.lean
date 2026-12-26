import ParserProofs.PlatformInterop
import ParserProofs.Runtime.ReceiverConstraintBounds
import ParserProofs.Runtime.TypeConstraintBoundRuntime
import ParserProofs.Runtime.TypeVarianceBoundsRuntime
import ParserProofs.TypeGraph
import ParserProofs.TypeInference

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section
namespace ParserProofs.Tests.IndexedLiteralExpectedType

open ParserProofs.IndexedLiteralExpectedType

-- Contextual adaptation: a bare or signed literal index narrows to the sole
-- eligible candidate's non-Int integer primitive parameter type.

example : contextualExpectedType true 0 [⟨true, 1, some .long⟩] = some .long := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .uint⟩] = some .uint := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ulong⟩] = some .ulong := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .byte⟩] = some .byte := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .short⟩] = some .short := by decide

-- A multi-parameter get/set signature adapts the literal at each in-range position.
example : contextualExpectedType true 1 [⟨true, 2, some .long⟩] = some .long := by decide

-- Int, floating, boolean, char, and the narrow unsigned kinds never steer the adaptation.
example : contextualExpectedType true 0 [⟨true, 1, some .int⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ubyte⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ushort⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .float⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .double⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .boolean⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .char⟩] = none := by decide

-- A non-literal index never adapts.
example : contextualExpectedType false 0 [⟨true, 1, some .long⟩] = none := by decide

-- Zero or several eligible candidates leave the literal at its default type.
example : contextualExpectedType true 0 [] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .long⟩, ⟨true, 1, some .long⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .long⟩, ⟨true, 1, some .byte⟩] = none := by decide

-- Candidates without a signature or with too few parameters are not eligible.
example : contextualExpectedType true 0 [⟨false, 1, some .long⟩, ⟨true, 1, some .long⟩] = some .long := by decide
example : contextualExpectedType true 1 [⟨true, 1, some .long⟩] = none := by decide
example : contextualExpectedType true 0 [⟨false, 0, none⟩] = none := by decide

-- A non-primitive parameter type never adapts even when unique.
example : contextualExpectedType true 0 [⟨true, 1, none⟩] = none := by decide

-- Unchecked view adaptation: byte, short, int, and long source elements narrow the literal.

example : uncheckedViewExpectedType ⟨true, true, true, true, some .byte, true, true⟩ = some .byte := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .short, true, true⟩ = some .short := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .int, true, true⟩ = some .int := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, true, true⟩ = some .long := by decide

-- Floating, unsigned, boolean, and char source elements never narrow through the view.
example : uncheckedViewExpectedType ⟨true, true, true, true, some .float, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .double, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .uint, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .ulong, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .boolean, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .char, true, true⟩ = none := by decide

-- Every failed gate suppresses the adaptation.
example : uncheckedViewExpectedType ⟨false, true, true, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, false, true, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, false, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, false, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, false, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, true, false⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, none, true, true⟩ = none := by decide

end ParserProofs.Tests.IndexedLiteralExpectedType

end

section
namespace ParserProofs.Tests.InferredFunctionReturns

open ParserProofs.InferredFunctionReturns

#guard chooseStart ⟨true, false, false, false⟩ == .eager
#guard chooseStart ⟨true, false, false, true⟩ == .eager
#guard chooseStart ⟨false, false, false, false⟩ == .skip
#guard chooseStart ⟨true, true, false, false⟩ == .skip
#guard chooseStart ⟨true, false, true, false⟩ == .skip

#guard chooseProbe ⟨false, false⟩ == .keep
#guard chooseProbe ⟨true, false⟩ == .rollback
#guard chooseProbe ⟨true, true⟩ == .keep

#guard chooseRecursion ⟨false, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, true, false⟩ == .deferAndDiagnose
#guard chooseRecursion ⟨true, true, true⟩ == .deferOnly

end ParserProofs.Tests.InferredFunctionReturns

end

section

/-! ## TypeGraph -/

namespace ParserProofs.Tests.TypeGraph

open ParserProofs.TypeGraph

private inductive Query where
  | capture (type : UInt32)
  | inspect (type : UInt32)
  | bounds (symbol : UInt32)
  | nominal (symbol : UInt32)
  deriving DecidableEq

private def log (query : Query) (answer : α) : StateM (List Query) α := do
  modify (query :: ·)
  return answer

private def queries : Queries (StateM (List Query)) where
  readableCapture := fun type => log (.capture type) (if type == 3 then 4 else type)
  inspect := fun type => log (.inspect type) (match type with
    | 0 => .parameter 10 none
    | 1 => .intersection [2, 3, 7, 8]
    | 2 => .parameter 10 (some 9)
    | 4 => .parameter 11 (some 5)
    | 5 => .nominal 50 12
    | 7 => .nominal 70 13
    | 8 => .nominal 80 14
    | _ => .terminal)
  declaredBounds := fun symbol => log (.bounds symbol) [1, 9]
  matchesNominal := fun symbol => log (.nominal symbol) (symbol != 12)

theorem findsFirstMatchWithOnlyNecessaryQueries :
    let run := (firstMatchingNominal queries [0] {}).run []
    run.1 = some 70 ∧ run.2.reverse = [
      .capture 0, .inspect 0, .bounds 10,
      .capture 1, .inspect 1, .capture 2, .inspect 2,
      .capture 3, .inspect 4, .capture 5, .inspect 5, .nominal 12,
      .capture 7, .inspect 7, .nominal 13
    ] := by
  native_decide

-- A mutual bound cycle may not hide the first matching sibling or prevent a
-- completed no-match traversal. The same symbol also appears as a captured type.
private def cyclicQueries : Queries Id where
  readableCapture := pure
  inspect := fun type => match type with
    | 0 => .intersection [1, 2, 5, 6]
    | 1 => .parameter 10 none
    | 2 => .parameter 10 (some 9)
    | 3 => .parameter 11 none
    | 4 => .nominal 40 14
    | 5 => .nominal 50 15
    | 6 => .nominal 60 16
    | 9 => .nominal 90 17
    | _ => .terminal
  declaredBounds := fun symbol => if symbol == 10 then [3] else [1, 4]
  matchesNominal := fun symbol => symbol == 15 || symbol == 16 || symbol == 17

#guard (firstMatchingNominal cyclicQueries [0] {}).run == some 50
#guard (firstMatchingNominal cyclicQueries [1, 2] {}).run == none


-- A shared DAG node remains observable on each separate structural path.
private def sharedQueries : Queries (StateM (List Query)) where
  readableCapture := fun type => log (.capture type) type
  inspect := fun type => log (.inspect type) (match type with
    | 0 => .intersection [1, 2, 3]
    | 1 | 2 => .intersection [5]
    | 5 => .nominal 50 15
    | 3 => .nominal 30 13
    | _ => .terminal)
  declaredBounds := fun symbol => log (.bounds symbol) []
  matchesNominal := fun symbol => log (.nominal symbol) (symbol == 13)

theorem sharedNodeKeepsBothVisitsAndFirstMatch :
    let run := (firstMatchingNominal sharedQueries [0] {}).run []
    run.1 = some 30 ∧ run.2.reverse = [
      .capture 0, .inspect 0,
      .capture 1, .inspect 1, .capture 5, .inspect 5, .nominal 15,
      .capture 2, .inspect 2, .capture 5, .inspect 5, .nominal 15,
      .capture 3, .inspect 3, .nominal 13
    ] := by native_decide

-- A new parameter resets only the structural path; its visited symbol is
-- retained, so the same structural node can occur in the new segment.
private def resetQueries : Queries (StateM (List Query)) where
  readableCapture := fun type => log (.capture type) type
  inspect := fun type => log (.inspect type) (match type with
    | 0 => .intersection [1, 2]
    | 1 => .parameter 10 none
    | 2 => .nominal 20 12
    | _ => .terminal)
  declaredBounds := fun symbol => log (.bounds symbol) [0]
  matchesNominal := fun symbol => log (.nominal symbol) true

theorem parameterRestartsOnlyStructuralSegment :
    let run := (firstMatchingNominal resetQueries [0] {}).run []
    run.1 = some 20 ∧ run.2.reverse = [
      .capture 0, .inspect 0, .capture 1, .inspect 1, .bounds 10,
      .capture 0, .inspect 0, .capture 1, .inspect 1,
      .capture 2, .inspect 2, .nominal 12
    ] := by native_decide

-- A malformed structural-only cycle must fail the entire search; the later
-- matching sibling is not a valid result from an invalid graph.
private def structuralCycleQueries : Queries (StateM (List Query)) where
  readableCapture := fun type => log (.capture type) type
  inspect := fun type => log (.inspect type) (match type with
    | 0 => .intersection [1, 2]
    | 1 => .intersection [0]
    | 2 => .nominal 20 12
    | _ => .terminal)
  declaredBounds := fun symbol => log (.bounds symbol) []
  matchesNominal := fun symbol => log (.nominal symbol) true

theorem malformedStructuralCycleFailsWholeTraversal :
    let run := (firstMatchingNominal structuralCycleQueries [0] {}).run []
    run.1 = none ∧ run.2.reverse = [
      .capture 0, .inspect 0, .capture 1, .inspect 1, .capture 0
    ] := by native_decide

-- Deep valid structural chains are not cut off at an arbitrary limit.
private def deepQueries : Queries Id where
  readableCapture := pure
  inspect := fun id => if id < 4096 then .intersection [id + 1] else .nominal id 9
  declaredBounds := fun _ => []
  matchesNominal := fun _ => true

example : (firstMatchingNominal deepQueries [0] {}).run = some 4096 := by native_decide

end ParserProofs.Tests.TypeGraph

namespace ParserProofs.Tests.CollectionFallbackElement

open ParserProofs.CollectionFallbackElement

example : select #[.parameter [1, 3], .parameter [0, 2],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

example : select #[.intersection [1, 2], .nominal ⟨false, 1, none, none, none⟩,
    .nominal ⟨false, 1, some 9, none, none⟩] 0 none false = .element 0 := by decide

example : select #[.nominal ⟨true, 2, none, some 9, none⟩] 0 none true = .entry 0 9 := by decide

example : select #[.nominal ⟨true, 2, some 5, some 9, none⟩] 0 none false = .element 0 := by decide

example : select #[.intersection [1, 2], .parameter [0, 3],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

end ParserProofs.Tests.CollectionFallbackElement

namespace ParserProofs.Tests.PrimitiveUpperBound

open ParserProofs.PrimitiveUpperBound

-- Declared bound cycles are valid. Every new parameter starts another
-- structural segment while the global visited symbol set survives.
private def cyclicBounds : Array Node :=
  #[.parameter .nonNull 100 #[1],
    .capture .nonNull 2,
    .parameter .nonNull 101 #[0, 3],
    .primitive ⟨7, .nonNull⟩]

#guard resolve cyclicBounds .arithmetic == some ⟨7, .nonNull⟩
#guard resolve cyclicBounds .value == some ⟨7, .nonNull⟩

-- Visiting an already ambiguous branch must still record its parameter before
-- a sibling considers that symbol. The sibling's unique primitive wins.
private def sharedParameter : Array Node :=
  #[.intersection #[1, 2, 5],
    .intersection #[3, 4, 2],
    .parameter .nonNull 100 #[4],
    .primitive ⟨3, .nonNull⟩,
    .primitive ⟨4, .nonNull⟩,
    .primitive ⟨7, .nonNull⟩]

#guard resolve sharedParameter .arithmetic == some ⟨7, .nonNull⟩
#guard resolve sharedParameter .value == some ⟨7, .nonNull⟩

-- A repeated structural node in different parameter segments is allowed.
-- A cycle entirely within one structural segment is not a valid interned graph.
private def repeatedStructuralNode : Array Node :=
  #[.intersection #[1, 2],
    .parameter .nonNull 100 #[0],
    .primitive ⟨7, .nonNull⟩]

#guard resolve repeatedStructuralNode .arithmetic == some ⟨7, .nonNull⟩

private def malformedCycle : Array Node :=
  #[.intersection #[0, 1], .primitive ⟨7, .nonNull⟩]

#guard resolve malformedCycle .arithmetic == none

open ParserProofs.Runtime.PrimitiveUpperBound in
#guard
  let result := run ⟨#[4, 5, 0, 100, 1, 1, 4, 0, 2, 5, 0, 101, 2, 0, 3, 2, 7, 0], true⟩
  result.status == 2 && result.identity == 7 && result.nullability == .nonNull

end ParserProofs.Tests.PrimitiveUpperBound

end
end

section

namespace ParserProofs.Tests.ReceiverConstraintBounds

open ParserProofs.Runtime.ReceiverConstraintBounds

#guard (run ⟨#[], 0⟩).bounds == #[]
#guard (run ⟨#[9, 9, 8], 0⟩).bounds == #[9, 9, 8]
#guard (run ⟨#[9, 9, 8], 3⟩).bounds == #[9, 9, 8]
#guard (run ⟨#[9, 9, 8], 100⟩).bounds == #[9, 9, 8]
#guard (run ⟨#[4, 4, 7, 1, 4, 2, 1, 7], 3⟩).bounds == #[4, 4, 7, 1, 2, 1]
#guard (run ⟨#[0xFFFFFFFFFFFFFFFF, 0, 0xFFFFFFFFFFFFFFFF, 1, 1], 2⟩).bounds ==
    #[0xFFFFFFFFFFFFFFFF, 0, 1, 1]

end ParserProofs.Tests.ReceiverConstraintBounds

end

section
namespace ParserProofs.Tests.DestinationHOFBound

open ParserProofs.DestinationHOFBound

example : plan .mapTo false 1 .invariant .missing =
    ⟨.mutableCollection, 1, .useProjection, .unused⟩ := by
  decide

example : plan .mapKeysTo false 2 .out .«in» =
    ⟨.mutableMap, 2, .useProjection, .useProjection⟩ := by
  decide

example : plan .mapValuesTo false 1 .invariant .missing =
    ⟨.mutableMap, 2, .nothing, .nothing⟩ := by
  decide

example : plan .filterTo true 2 .star .out =
    ⟨.mutableMap, 2, .nothing, .useProjection⟩ := by
  decide

example : plan .filterTo false 1 .star .missing =
    ⟨.mutableCollection, 1, .nothing, .unused⟩ := by
  decide

example : plan .filterIndexedTo true 2 .invariant .out =
    ⟨.mutableCollection, 1, .useProjection, .unused⟩ := by
  decide

example : (ParserProofs.Runtime.DestinationHOFBound.run ⟨8, false, 2, 0, 0⟩).valid = false := by
  rfl

end ParserProofs.Tests.DestinationHOFBound

-- Keep boundary checks for the same variance runtime module together.
namespace ParserProofs.Tests.TypeVarianceTransport

open ParserProofs.Runtime

-- Missing slots, variance tags, and the last-write order of duplicate variables.
#guard (LiftedTypeArgumentSubstitutionFFI.run ⟨#[3, 7, 0xffffffffffffffff, 7, 1, 0x300000001,
  0x200000002]⟩).pairs == #[7, 1, 7, 2]
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[0xffffffffffffffff]⟩).valid
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[1, 0x100000000, 0]⟩).valid
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[0, 0x400000000]⟩).valid

example : (CapturedUpperBound.run ⟨⟨#[]⟩, 0⟩).code = 1 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 1⟩).code = 1 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 2⟩).code = 0 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 255⟩).code = 0 := by decide
example : (CapturedUpperBound.run ⟨⟨#[5]⟩, 1⟩).code = 2 := by decide
example : (CapturedUpperBound.run ⟨⟨#[0]⟩, 1⟩).code = 2 := by decide
example : (CapturedUpperBound.run ⟨⟨#[255]⟩, 1⟩).code = 2 := by decide

example : (TypeArgumentSubstitution.run ⟨⟨#[]⟩⟩).projection = 0 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[0, 1, 2]⟩⟩).projection = 1 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[2, 0, 3]⟩⟩).projection = 3 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[3, 255]⟩⟩).projection = 255 := by decide

end ParserProofs.Tests.TypeVarianceTransport
end

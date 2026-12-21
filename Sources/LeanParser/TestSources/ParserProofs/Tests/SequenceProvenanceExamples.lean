import ParserProofs.Sequence

namespace ParserProofs.Tests.SequenceProvenanceExamples

open ParserProofs.SequenceProvenanceFacts

-- MARK: - Decision-table instances (executable specification)
--
-- Every combination the migration must preserve, phrased as closed masks.
-- Bit 0 is `list`, bit 4 `sequence` (RuntimeSequenceBox), bit 5
-- `sequenceSourceObject`, bit 12 `listIterator`, bit 16 `sequenceType`.

/-- A lone runtime-box fact is decisive. -/
example : representation (1 <<< 4) = .runtimeBox := by decide

/-- A lone source-object fact is decisive. -/
example : representation (1 <<< 5) = .sourceObject := by decide

/-- A statically Sequence-typed value of unknown origin stays unknown even
    though the static bit is set. -/
example : representation (1 <<< 16) = .unknown := by decide

/-- A lone unrelated runtime fact (here `listIterator`, bit 12) is positive
    evidence against Sequence. -/
example : representation (1 <<< 12) = .notSequence := by decide

/-- A lone static collection fact (here `list`, bit 0) is positive evidence
    against Sequence. -/
example : representation (1 <<< 0) = .notSequence := by decide

/-- The empty input carries no evidence either way. -/
example : representation 0 = .unknown := by decide

/-- The contradictory pair produced by a branch merge is unknown, and
    resolution drops it to the empty mask. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 5)) = .unknown ∧
    resolveProvenance ((1 <<< 4) ||| (1 <<< 5)) = 0 := by decide

/-- Provenance mixed with an unrelated runtime fact is unknown on both the
    box and the source-object side. -/
example :
    representation ((1 <<< 4) ||| (1 <<< 12)) = .unknown ∧
    representation ((1 <<< 5) ||| (1 <<< 12)) = .unknown := by decide

/-- Provenance wins over static evidence: a runtime box that is also
    statically Sequence-typed is still a decisive box. -/
example : representation ((1 <<< 4) ||| (1 <<< 16)) = .runtimeBox := by decide

/-- A static `.sequenceType` shadowed by other static facts stays unknown:
    the static bit 16 dominates the static-type axis. -/
example : representation ((1 <<< 16) ||| (1 <<< 0)) = .unknown := by decide

/-- Resolution of a clashing union preserves every unrelated fact: the
    merged `listIterator` evidence survives and decides `notSequence`. -/
example :
    representation (resolveProvenance ((1 <<< 4) ||| (1 <<< 5) ||| (1 <<< 12))) = .notSequence := by
  decide

/-- The seeded-union scenario end to end: two branches copy a runtime box
    and a source object into one slot; the union is contradictory, resolution
    clears both bits, and the slot is indistinguishable from the empty input. -/
example :
    let union := (1 <<< 4) ||| (1 <<< 5)
    representation union = .unknown ∧
    resolveProvenance union = 0 ∧
    representation (resolveProvenance union) = representation 0 := by decide

/-- Resolution is transparent for every mask without a clash. -/
example : resolveProvenance ((1 <<< 4) ||| (1 <<< 16)) = (1 <<< 4) ||| (1 <<< 16) := by decide

end ParserProofs.Tests.SequenceProvenanceExamples

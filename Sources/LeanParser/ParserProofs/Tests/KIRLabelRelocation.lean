import ParserProofs.KIRLabelRelocation

namespace ParserProofs.Tests.KIRLabelRelocation

open ParserProofs.KIRLabelRelocation

-- Label sharing: one definition referenced by a jump and a conditional jump
-- moves all three occurrences to the same fresh id, keeping the sparse
-- source ids densely packed above the existing maximum.
def sparseShared : List Row := [
  ⟨.labelDef, 10000⟩, ⟨.jump, 10000⟩, ⟨.plainTarget, 10007⟩, ⟨.labelDef, 10007⟩, ⟨.jump, 20000⟩
]

example : relocate sparseShared (some 10007) = [
  ⟨.labelDef, 10008⟩, ⟨.jump, 10008⟩, ⟨.plainTarget, 10009⟩, ⟨.labelDef, 10009⟩, ⟨.jump, 10010⟩
] := by native_decide

-- Boundary: the trigger is inclusive, so a lowest id equal to the existing
-- maximum still relocates.
example : (relocate sparseShared (some 10000)).head? = some ⟨.labelDef, 10001⟩ := by native_decide

-- One past the boundary the stream already clears the existing maximum and
-- passes through unchanged.
example : relocate sparseShared (some 9999) = sparseShared := by native_decide

-- Without an existing maximum there is nothing to collide with.
example : relocate sparseShared none = sparseShared := by native_decide

-- External/internal targets: a marker whose decoded target is defined in the
-- same stream relocates with it and stays a marker; a marker to a target the
-- stream does not define belongs to an enclosing scope and passes through.
def mixedMarkers : List Row := [
  ⟨.jump, -5⟩, ⟨.labelDef, 5⟩, ⟨.jump, -7⟩
]

example : relocate mixedMarkers (some 5) = [
  ⟨.jump, -6⟩, ⟨.labelDef, 6⟩, ⟨.jump, -7⟩
] := by native_decide

-- The marker round-trip holds for the positive labels the lowering pipeline
-- hands out, which is what keeps an enclosing-loop jump decodable after any
-- number of relocations.
example : labelFor (markerFor 10000) = some 10000 := by native_decide

-- Rows without any label-carrying instruction have an empty id set, so they
-- never relocate even when the existing stream is saturated.
example : relocate ([] : List Row) (some 3) = [] := by native_decide

-- A stream of only externally-scoped jumps has no local ids either; nothing
-- is remapped even though the operands are negative markers.
example : relocate [⟨.jump, -5⟩] (some 10000) = [⟨.jump, -5⟩] := by native_decide

end ParserProofs.Tests.KIRLabelRelocation

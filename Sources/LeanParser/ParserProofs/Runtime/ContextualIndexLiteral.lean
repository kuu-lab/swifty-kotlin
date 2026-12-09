/-
Record-shaped contextual integer literal adaptation for the generated word binding.
-/
import ParserProofs.IndexedLiteralExpectedType

namespace ParserProofs.Runtime.ContextualIndexLiteral

open ParserProofs.IndexedLiteralExpectedType

structure ContextualInput where
  rows : Array UInt64
  parameterIndex : UInt64
  isLiteral : Bool

structure ContextualResult where
  expected : UInt8

/-- Candidate row word layout: bits 0-7 hold the primitive tag of the
    non-nullable parameter type at the indexed position (zero when the type
    is unavailable or not primitive), bit 8 the signature presence flag, and
    bits 16-63 the declared parameter count. -/
private def decodeRow (row : UInt64) : CandidateFacts :=
  { hasSignature := ((row >>> 8) &&& 1) == 1
    paramCount := (row >>> 16).toNat
    primitive := PrimitiveKind.ofTag (row &&& 0xff).toNat }

-- @describe word
def run (input : ContextualInput) : ContextualResult :=
  let candidates := input.rows.toList.map decodeRow
  match contextualExpectedType input.isLiteral input.parameterIndex.toNat candidates with
  | some primitive => ⟨(PrimitiveKind.tag primitive).toUInt8⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.ContextualIndexLiteral

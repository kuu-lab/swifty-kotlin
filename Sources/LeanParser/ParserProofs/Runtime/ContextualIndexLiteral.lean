/-
Record-shaped contextual integer literal adaptation for the generated word binding.
-/
import ParserProofs.TypeInference

namespace ParserProofs.Runtime.ContextualIndexLiteral

open ParserProofs.IndexedLiteralExpectedType

structure ContextualInput where
  rows : Array UInt64
  parameterIndex : UInt64
  isLiteral : Bool

structure ContextualResult where
  expected : Option PrimitiveKind

private def decodeRow (row : UInt64) : CandidateFacts :=
  { hasSignature := ((row >>> 8) &&& 1) == 1
    paramCount := (row >>> 16).toNat
    primitive := PrimitiveKind.ofTag (row &&& 0xff).toNat }

-- @describe word
def run (input : ContextualInput) : ContextualResult :=
  let candidates := input.rows.toList.map decodeRow
  ⟨contextualExpectedType input.isLiteral input.parameterIndex.toNat candidates⟩

end ParserProofs.Runtime.ContextualIndexLiteral

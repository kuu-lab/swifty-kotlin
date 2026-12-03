import ParserProofs.GlbDecision

set_option warningAsError true

namespace ParserProofs.Runtime.GlbDecisionFFI

open ParserProofs

/-- Input bits: 0 empty, 1 allEqual, 2 containsNothing, 3 containsNullableNothing,
    4 nullableNothingSubsumesAll. Output: 0 error, 1 single, 2 nullableNothing,
    3 nothing, 4 intersection. -/
@[export kswiftk_lean_glb_select]
def select (flags : UInt64) : UInt64 :=
  let bit (n : UInt64) := (flags / n) % 2 == 1
  match glbSelect (bit 1) (bit 2) (bit 4) (bit 8) (bit 16) with
  | .errorType => 0
  | .singleType => 1
  | .nullableNothing => 2
  | .nothing => 3
  | .intersection => 4

end ParserProofs.Runtime.GlbDecisionFFI

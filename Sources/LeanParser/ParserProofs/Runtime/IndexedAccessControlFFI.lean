import ParserProofs.IndexedAccessControl

set_option warningAsError true

namespace ParserProofs.Runtime.IndexedAccessControlFFI

open ParserProofs.IndexedAccessControl

def stageFromCode : Nat → Option Stage
  | 0 => some .start | 1 => some .afterExpression | 2 => some .afterComma
  | 3 => some .finish | 4 => some .done | _ => none

def stageCode : Stage → Nat
  | .start => 0 | .afterExpression => 1 | .afterComma => 2 | .finish => 3 | .done => 4

def actionCode : Action → Nat
  | .invalid => 0 | .parseExpression => 1 | .consumeComma => 2 | .finish => 3 | .accept => 4 | .reject => 5

@[export kswiftk_lean_indexed_access_step]
def indexedAccessStepFFI (stage atClose atComma parseSucceeded hasIndices : UInt8) : UInt64 :=
  match stageFromCode stage.toNat with
  | none => 18446744073709551615
  | some stage =>
    let facts : Facts := { atClose := atClose != 0, atComma := atComma != 0, parseSucceeded := parseSucceeded != 0, hasIndices := hasIndices != 0 }
    let result := step stage facts
    UInt64.ofNat (actionCode result.1 + stageCode result.2 * 256)

end ParserProofs.Runtime.IndexedAccessControlFFI

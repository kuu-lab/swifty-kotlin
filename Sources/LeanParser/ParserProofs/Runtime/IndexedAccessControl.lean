/-
Record-shaped indexed-access control step for the generated scalar binding.
-/
import ParserProofs.IndexedAccessControl

namespace ParserProofs.Runtime.IndexedAccessControl

open ParserProofs.IndexedAccessControl

structure Input where
  stage : UInt8
  atClose : UInt8
  atComma : UInt8
  parseSucceeded : UInt8
  hasIndices : UInt8

structure Result where
  packed : UInt64

def stageFromCode : Nat → Option Stage
  | 0 => some .start | 1 => some .afterExpression | 2 => some .afterComma
  | 3 => some .finish | 4 => some .done | _ => none

def stageCode : Stage → Nat
  | .start => 0 | .afterExpression => 1 | .afterComma => 2 | .finish => 3 | .done => 4

def actionCode : Action → Nat
  | .invalid => 0 | .parseExpression => 1 | .consumeComma => 2 | .finish => 3 | .accept => 4 | .reject => 5

-- @describe word
def run (input : Input) : Result :=
  match stageFromCode input.stage.toNat with
  | none => ⟨18446744073709551615⟩
  | some stage =>
    let facts : Facts := { atClose := input.atClose != 0, atComma := input.atComma != 0, parseSucceeded := input.parseSucceeded != 0, hasIndices := input.hasIndices != 0 }
    let result := step stage facts
    ⟨UInt64.ofNat (actionCode result.1 + stageCode result.2 * 256)⟩

end ParserProofs.Runtime.IndexedAccessControl

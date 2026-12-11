import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace TypeArguments.FFI

def annotationTypeArgumentEnd (input : Input) (index angles : Nat) (groups : GroupDepth) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if groups.isNested then
      annotationTypeArgumentEnd input (index + 1) angles (groups.step kind) fuel
    else match kind with
      | .openAngle => annotationTypeArgumentEnd input (index + 1) (angles + 1) groups fuel
      | .closeAngle => annotationTypeArgumentEnd input (index + 1) (angles - 1) groups fuel
      | .comma =>
        if angles == 0 then index
        else annotationTypeArgumentEnd input (index + 1) angles groups fuel
      | _ => annotationTypeArgumentEnd input (index + 1) angles (groups.step kind) fuel

theorem annotationTypeArgumentStopsAtTopLevelComma
    (comma : (input.get index).kind = .comma) (outer : groups.isNested = false) :
    annotationTypeArgumentEnd input index 0 groups (fuel + 1) = index := by
  simp [annotationTypeArgumentEnd, comma, outer]

theorem annotationTypeArgumentIgnoresAnglesInExpressionGroups
    (nested : groups.isNested = true)
    (angle : (input.get index).kind = .openAngle ∨ (input.get index).kind = .closeAngle) :
    annotationTypeArgumentEnd input index angles groups (fuel + 1) =
      annotationTypeArgumentEnd input (index + 1) angles groups fuel := by
  rcases angle with opening | closing
  · simp [annotationTypeArgumentEnd, opening, nested, GroupDepth.step]
  · simp [annotationTypeArgumentEnd, closing, nested, GroupDepth.step]

@[export kswiftk_lean_annotation_type_argument_end]
def annotationTypeArgumentEndFrom (context count start : USize) : IO UInt64 :=
  let input := callbackInput context count
  pure (annotationTypeArgumentEnd input start.toNat 0 {} (input.count - start.toNat)).toUInt64

end TypeArguments.FFI

import ParserProofs.SubtypeDecomposition

set_option warningAsError true

namespace ParserProofs.Runtime.SubtypeDecompositionFFI

open ParserProofs

/-- Input bits 0-1: subtype shape (0 typeParamNonNull, 1 typeParamOther,
    2 nothingNullable, 3 other). Bit 2: right side is nullable.
    Output: 0 varToVar, 1 nothingToVar, 2 nonNullSubtypeToVar, 3 subtypeToVar. -/
@[export kswiftk_lean_subtype_decomposition_decide]
def decide (flags : UInt64) : UInt64 :=
  let shapeTag := flags % 4
  let rightIsNullable := (flags / 4) % 2 == 1
  let shape :=
    match shapeTag with
    | 0 => SubtypeShape.typeParamNonNull
    | 1 => .typeParamOther
    | 2 => .nothingNullable
    | _ => .other
  match decomposeToVariable rightIsNullable shape with
  | .varToVar => 0
  | .nothingToVar => 1
  | .nonNullSubtypeToVar => 2
  | .subtypeToVar => 3

end ParserProofs.Runtime.SubtypeDecompositionFFI

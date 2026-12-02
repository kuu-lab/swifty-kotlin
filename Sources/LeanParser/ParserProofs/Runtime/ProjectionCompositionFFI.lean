import ParserProofs.ProjectionComposition

namespace ParserProofs.Runtime.ProjectionCompositionFFI

open ParserProofs.ProjectionComposition

def encode (projection : Projection) : UInt64 :=
  match projection with
  | .invariant => 0
  | .out => 1
  | .«in» => 2
  | .star => 3
  | .invalid => 4

-- Rows are invariant/out/in. Columns are invariant/out/in/star, four bits each.
def row (declaration : Variance) : UInt64 :=
  encode (compose declaration .invariant) |||
    (encode (compose declaration .out) <<< 4) |||
    (encode (compose declaration .«in») <<< 8) |||
    (encode (compose declaration .star) <<< 12)

@[export kswiftk_lean_parser_projection_composition_table]
def table (_ : UInt8) : UInt64 :=
  row .invariant ||| (row .out <<< 16) ||| (row .«in» <<< 32)

def rowShift (declaration : Variance) : UInt64 :=
  match declaration with
  | .invariant => 0
  | .out => 16
  | .«in» => 32

def columnShift (useSite : UseSite) : UInt64 :=
  match useSite with
  | .invariant => 0
  | .out => 4
  | .«in» => 8
  | .star => 12

theorem table_entry (declaration : Variance) (useSite : UseSite) :
    (table 0 >>> (rowShift declaration + columnShift useSite)) &&& 0xf =
      encode (compose declaration useSite) := by
  cases declaration <;> cases useSite <;> decide

end ParserProofs.Runtime.ProjectionCompositionFFI

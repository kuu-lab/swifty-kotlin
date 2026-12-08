/-
Record-shaped projection composition table for the generated scalar binding.
-/
import ParserProofs.ProjectionComposition

namespace ParserProofs.Runtime.ProjectionComposition

open ParserProofs.ProjectionComposition

structure Input where
  unused : UInt8

structure Result where
  table : UInt64

def encode (projection : Projection) : UInt64 :=
  match projection with
  | .invariant => 0
  | .out => 1
  | .«in» => 2
  | .star => 3
  | .invalid => 4

def row (declaration : Variance) : UInt64 :=
  encode (compose declaration .invariant) |||
    (encode (compose declaration .out) <<< 4) |||
    (encode (compose declaration .«in») <<< 8) |||
    (encode (compose declaration .star) <<< 12)

-- @describe word
def run (_ : Input) : Result :=
  ⟨row .invariant ||| (row .out <<< 16) ||| (row .«in» <<< 32)⟩

end ParserProofs.Runtime.ProjectionComposition

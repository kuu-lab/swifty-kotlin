import ParserProofs.TypeArgumentSubstitution

namespace ParserProofs.Runtime.TypeArgumentSubstitution

open ParserProofs.TypeArgumentSubstitution

private def decode (tag : UInt8) : Option Projection :=
  match tag with
  | 0 => some .invariant
  | 1 => some .contravariant
  | 2 => some .covariant
  | 3 => some .star
  | _ => none

private def encode : Projection → UInt8
  | .invariant => 0
  | .contravariant => 1
  | .covariant => 2
  | .star => 3

@[export kswiftk_lean_type_argument_substitution_compute]
def select (chain : ByteArray) : UInt8 :=
  let result := chain.foldlM (m := Option) (fun outer tag => (decode tag).map (compose outer)) .invariant
  (result.map encode).getD 255

end ParserProofs.Runtime.TypeArgumentSubstitution

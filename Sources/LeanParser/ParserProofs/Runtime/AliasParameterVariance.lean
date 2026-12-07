import ParserProofs.AliasParameterVariance

namespace ParserProofs.Runtime.AliasParameterVariance

open ParserProofs.AliasParameterVariance

@[extern "kswiftk_lean_alias_parameter_load"]
opaque loadNode (context : USize) (type : UInt32) : IO UInt64

@[extern "kswiftk_lean_alias_parameter_read_child"]
opaque readChild (context index : USize) : IO UInt64

private def decodeEdge (word : UInt64) : Edge :=
  let type := word.toNat.toUInt32
  match word >>> 32 with
  | 0 => .child type .invariant
  | 1 => .child type .out
  | 2 => .child type .input
  | _ => .star

private def load (context : USize) (type : UInt32) : IO Node := do
  let header ← loadNode context type
  if header >>> 63 != 0 then
    return .parameter header.toNat.toUInt32
  let mut edges := []
  for index in [0:header.toNat] do
    let word ← readChild context index.toUSize
    edges := decodeEdge word :: edges
  return .branches edges.reverse

@[export kswiftk_lean_alias_parameter_variance_compute]
def compute (context : USize) (root parameter : UInt32) (maxDepth : UInt64) : IO UInt64 := do
  let mask ← positions (load context) parameter (maxDepth.toNat + 1) .out root
  return declaredVarianceTag mask

end ParserProofs.Runtime.AliasParameterVariance

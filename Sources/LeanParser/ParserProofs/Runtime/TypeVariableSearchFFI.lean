import ParserProofs.TypeVariableSearch

namespace ParserProofs.Runtime.TypeVariableSearchFFI

@[extern "kswiftk_lean_type_variable_load_node"]
opaque loadNode (context : USize) (node : UInt32) : IO UInt64

@[extern "kswiftk_lean_type_variable_read_child"]
opaque readChild (context : USize) (index : USize) : IO UInt32

private def load (context : USize) (node : Nat) : IO TypeVariableSearch.Node := do
  -- The low bits indicate mapped and captured parameters. The rest is the child count.
  let header ← loadNode context (UInt32.ofNat node)
  let mut children := []
  for index in [:(header >>> 2).toNat] do
    let child ← readChild context (USize.ofNat index)
    children := child.toNat :: children
  return ⟨header &&& 1 != 0, header &&& 2 != 0, children.reverse⟩

@[export kswiftk_lean_type_variable_search]
def search (context : USize) (root : UInt32) : IO Bool :=
  TypeVariableSearch.containsWith (load context) root

end ParserProofs.Runtime.TypeVariableSearchFFI

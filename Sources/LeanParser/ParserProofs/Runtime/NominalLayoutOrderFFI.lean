import ParserProofs.NominalLayoutOrder

namespace ParserProofs.Runtime.NominalLayoutOrderFFI

@[extern "kswiftk_lean_nominal_layout_read_root"]
opaque readRoot (context : USize) (index : USize) : UInt32

@[extern "kswiftk_lean_nominal_layout_load_parents"]
opaque loadParents (context : USize) (node : UInt32) : IO USize

@[extern "kswiftk_lean_nominal_layout_read_parent"]
opaque readParent (context : USize) (index : USize) : IO UInt32

@[extern "kswiftk_lean_nominal_layout_emit"]
opaque emit (context : USize) (kind : UInt8) (node : UInt32) : IO Unit

private def parents (context : USize) (node : Nat) : IO (List Nat) := do
  let count ← loadParents context (UInt32.ofNat node)
  let mut supers := []
  for i in [:count.toNat] do
    let parent ← readParent context (USize.ofNat i)
    supers := parent.toNat :: supers
  return supers.reverse

private def emitIssue (context : USize) (kind : NominalLayoutOrder.IssueKind) (node : Nat) : IO Unit :=
  let code : UInt8 := match kind with
    | .cycle => 1
    | .depth => 2
    | .count => 3
  emit context code (UInt32.ofNat node)

@[export kswiftk_lean_nominal_layout_compute]
def compute (context rootCount : USize) (maxDepth maxTypes : UInt64) : IO Unit := do
  let mut roots := []
  for i in [:rootCount.toNat] do
    roots := (readRoot context (USize.ofNat i)).toNat :: roots
  let plan ← NominalLayoutOrder.planWith (parents context) (emitIssue context)
    roots.reverse maxDepth.toNat maxTypes.toNat
  for node in plan.order do
    emit context 0 (UInt32.ofNat node)

end ParserProofs.Runtime.NominalLayoutOrderFFI

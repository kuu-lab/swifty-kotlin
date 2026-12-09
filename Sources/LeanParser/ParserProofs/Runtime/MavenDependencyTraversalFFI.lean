import ParserProofs.MavenDependencyTraversal

namespace ParserProofs.Runtime.MavenDependencyTraversalFFI

open ParserProofs.MavenDependencyTraversal

@[extern "kswiftk_lean_maven_traversal_read_excluded"]
opaque readExcluded (context index : USize) : UInt64

@[extern "kswiftk_lean_maven_traversal_read_edge"]
opaque readEdge (context index : USize) : IO (UInt64 × UInt64 × Bool)

@[extern "kswiftk_lean_maven_traversal_emit_request"]
opaque emitRequest (context : USize) (version : UInt64) (strict : Bool) : IO Unit

@[extern "kswiftk_lean_maven_traversal_load_descriptor"]
opaque loadDescriptor (context : USize) (moduleID : UInt64) : IO (USize × USize)

@[extern "kswiftk_lean_maven_traversal_finish_module"]
opaque finishModule (context : USize) (moduleID : UInt64) : IO Unit

private def readEdges (context : USize) (start count : Nat) : IO (Array Edge) := do
  let mut edges := Array.emptyWithCapacity count
  for index in [start:start + count] do
    let (moduleID, version, strict) ← readEdge context (USize.ofNat index)
    edges := edges.push ⟨moduleID, ⟨version, strict⟩⟩
  return edges

private def load (context : USize) (moduleID : UInt64)
    (requests : List Request) : IO (Option Descriptor) := do
  for entry in requests do
    emitRequest context entry.version entry.strict
  let (count, constraintCount) ← loadDescriptor context moduleID
  if count == USize.ofNat (USize.size - 1) then return none
  let constraints ← readEdges context 0 constraintCount.toNat
  let dependencies ← readEdges context constraintCount.toNat (count.toNat - constraintCount.toNat)
  return some ⟨constraints, dependencies⟩

@[export kswiftk_lean_maven_traversal_compute]
def compute (context rootCount excludedCount : USize) : IO Unit := do
  let mut excluded : Std.HashSet UInt64 := {}
  for index in [:excludedCount.toNat] do
    excluded := excluded.insert (readExcluded context (USize.ofNat index))
  let roots ← readEdges context 0 rootCount.toNat
  let result ← traverse excluded roots (load context)
  for moduleID in result.order do
    for entry in requestsFor result moduleID do
      emitRequest context entry.version entry.strict
    finishModule context moduleID

end ParserProofs.Runtime.MavenDependencyTraversalFFI

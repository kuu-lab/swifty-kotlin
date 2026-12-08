import Std.Data.HashMap
import Std.Data.HashSet
import ParserProofs.DeclarationReferenceEdges

set_option warningAsError true

namespace ParserProofs.Runtime.DeclarationReferenceEdgesFFI

open ParserProofs.DeclarationReferenceEdges

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private structure FastDecl where
  id : Nat
  name : Nat
  identifiers : Array Nat
  deriving Inhabited

private def readNat (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Declaration reference edges expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readNatArray (context : USize) (inputCount start count : Nat) : IO (Array Nat) := do
  if start > inputCount || count > inputCount - start then
    throw (IO.userError "Declaration reference edges input ended inside a list")
  let mut result : Array Nat := Array.mkEmpty count
  for offset in [:count] do
    result := result.push (readInput context (UInt64.ofNat (start + offset))).toNat
  return result

private def readDecl (context : USize) (inputCount index : Nat) : IO (FastDecl × Nat) := do
  let id ← readNat context inputCount index "a declaration ID"
  let name ← readNat context inputCount (index + 1) "a declaration name"
  let identifierCount ← readNat context inputCount (index + 2) "an identifier count"
  let identifiers ← readNatArray context inputCount (index + 3) identifierCount
  return ({ id := id, name := name, identifiers := identifiers }, index + 3 + identifierCount)

/-- Input is a declaration count followed by interned numeric `(id, name, identifiers)`
    triples, then a convention-name count and its interned names. Output contains one
    reference count and target IDs for every input declaration, in input order. -/
@[export kswiftk_lean_declaration_reference_edges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let declarationCount ← readNat context total 0 "a declaration count"
  let mut index := 1
  let mut declarations : Array FastDecl := Array.mkEmpty declarationCount
  for _ in [:declarationCount] do
    let (declaration, next) ← readDecl context total index
    declarations := declarations.push declaration
    index := next
  let conventionCount ← readNat context total index "a convention name count"
  let conventions ← readNatArray context total (index + 1) conventionCount
  index := index + 1 + conventionCount
  if index != total then
    throw (IO.userError "Declaration reference edges input has trailing words")

  let mut indicesByName : Std.HashMap Nat (Array Nat) := {}
  for idx in [:declarations.size] do
    let name := declarations[idx]!.name
    let existing := indicesByName.getD name #[]
    indicesByName := indicesByName.insert name (existing.push idx)

  let mut conventionNames : Std.HashSet Nat := {}
  for name in conventions do
    conventionNames := conventionNames.insert name

  let mut conventionTargetIndices : Array Nat := #[]
  for idx in [:declarations.size] do
    if conventionNames.contains declarations[idx]!.name then
      conventionTargetIndices := conventionTargetIndices.push idx

  let mut outCursor : Nat := 0
  for source in declarations do
    let mut seen : Std.HashSet Nat := {}
    let mut matchedIndices : Array Nat := #[]
    for targetIdx in conventionTargetIndices do
      if declarations[targetIdx]!.id != source.id then
        seen := seen.insert targetIdx
        matchedIndices := matchedIndices.push targetIdx
    for ident in source.identifiers do
      if let some bucket := indicesByName[ident]? then
        for targetIdx in bucket do
          if declarations[targetIdx]!.id != source.id && !seen.contains targetIdx then
            seen := seen.insert targetIdx
            matchedIndices := matchedIndices.push targetIdx
    let sortedIndices := matchedIndices.qsort (· < ·)
    writeOutput context (UInt64.ofNat outCursor) (UInt64.ofNat sortedIndices.size)
    outCursor := outCursor + 1
    for targetIdx in sortedIndices do
      writeOutput context (UInt64.ofNat outCursor) (UInt64.ofNat declarations[targetIdx]!.id)
      outCursor := outCursor + 1

  return UInt64.ofNat outCursor

end ParserProofs.Runtime.DeclarationReferenceEdgesFFI

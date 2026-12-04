import ParserProofs.DeclarationReferenceEdges

set_option warningAsError true

namespace ParserProofs.Runtime.DeclarationReferenceEdgesFFI

open ParserProofs.DeclarationReferenceEdges

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def readNat (context : USize) (inputCount index : Nat) (label : String) : IO Nat := do
  if index >= inputCount then
    throw (IO.userError s!"Declaration reference edges expects {label}")
  return (readInput context (UInt64.ofNat index)).toNat

private def readNatList (context : USize) (inputCount start count : Nat) : IO (List Nat) := do
  if start > inputCount || count > inputCount - start then
    throw (IO.userError "Declaration reference edges input ended inside a list")
  let mut reversed : List Nat := []
  for offset in [:count] do
    reversed := (readInput context (UInt64.ofNat (start + offset))).toNat :: reversed
  return reversed.reverse

private def readDecl (context : USize) (inputCount index : Nat) : IO (DGDecl × Nat) := do
  let id ← readNat context inputCount index "a declaration ID"
  let name ← readNat context inputCount (index + 1) "a declaration name"
  let identifierCount ← readNat context inputCount (index + 2) "an identifier count"
  let identifiers ← readNatList context inputCount (index + 3) identifierCount
  return ({ id := id, name := name, identifiers := identifiers }, index + 3 + identifierCount)

/-- Input is a declaration count followed by interned numeric `(id, name, identifiers)`
    triples, then a convention-name count and its interned names. Output contains one
    reference count and target IDs for every input declaration, in input order. -/
@[export kswiftk_lean_declaration_reference_edges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  let declarationCount ← readNat context total 0 "a declaration count"
  let mut index := 1
  let mut reversedDeclarations : List DGDecl := []
  for _ in [:declarationCount] do
    let (declaration, next) ← readDecl context total index
    reversedDeclarations := declaration :: reversedDeclarations
    index := next
  let conventionCount ← readNat context total index "a convention name count"
  let conventions ← readNatList context total (index + 1) conventionCount
  index := index + 1 + conventionCount
  if index != total then
    throw (IO.userError "Declaration reference edges input has trailing words")
  let declarations := reversedDeclarations.reverse
  let references := dgBuild declarations conventions
  let encoded := references.flatMap fun targetIDs =>
    UInt64.ofNat targetIDs.length :: targetIDs.map UInt64.ofNat
  writeAll context encoded

end ParserProofs.Runtime.DeclarationReferenceEdgesFFI

import ParserProofs.DependencyRecompilation

/-!
FFI wrapper for dependency-graph recompilation closure.

Input layout:
`[fileCount, symbolCount, packageCount, changedCount, allCount,
  changedFile..., allFile...,
  per-file records...]`

Each file record is:
`[providedCount, providedSymbol..., dependedCount, dependedSymbol...,
  hasPackage, package?, wildcardCount, wildcardPackage...]`

Package ID 0 is reserved for the empty package. File indices refer to the
union file table chosen by Swift; output positions index `allFiles` order.
-/
namespace ParserProofs.Runtime.DependencyRecompilationFFI

open ParserProofs.DependencyRecompilation

@[extern "kswiftk_lean_dependency_recompilation_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_dependency_recompilation_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private structure DGInputData where
  files : Array DGFile
  symbolCount : Nat
  packageCount : Nat
  changed : List Nat
  allFiles : Array Nat

private def readNatList (context : USize) (inputCount cursor count limit : Nat) :
    Option (List Nat × Nat) := do
  guard (count ≤ inputCount - cursor)
  let mut values : List Nat := []
  let mut next := cursor
  for _ in [:count] do
    let value := (readWord context next.toUInt64).toNat
    guard (value < limit)
    values := value :: values
    next := next + 1
  return (values.reverse, next)

private def readFileRecord (context : USize) (inputCount cursor symbolCount packageCount : Nat) :
    Option (DGFile × Nat) := do
  guard (cursor < inputCount)
  let providedCount := (readWord context cursor.toUInt64).toNat
  let mut next := cursor + 1
  let (provided, afterProvided) ← readNatList context inputCount next providedCount symbolCount
  next := afterProvided
  guard (next < inputCount)
  let dependedCount := (readWord context next.toUInt64).toNat
  next := next + 1
  let (depended, afterDepended) ← readNatList context inputCount next dependedCount symbolCount
  next := afterDepended
  guard (next < inputCount)
  let hasPackage := (readWord context next.toUInt64).toNat
  next := next + 1
  let (package, afterPackage) ←
    if hasPackage == 0 then
      pure (none, next)
    else if hasPackage == 1 then
      do
        guard (next < inputCount)
        let package := (readWord context next.toUInt64).toNat
        guard (package < packageCount)
        pure (some package, next + 1)
    else
      none
  next := afterPackage
  guard (next < inputCount)
  let wildcardCount := (readWord context next.toUInt64).toNat
  next := next + 1
  let (wildcards, afterWildcards) ← readNatList context inputCount next wildcardCount packageCount
  next := afterWildcards
  return ({ provided := provided, depended := depended, package := package,
            wildcards := wildcards }, next)

private def readInputData (context : USize) (inputCount : Nat) : Option DGInputData := do
  guard (inputCount ≥ 5)
  let fileCount := (readWord context 0).toNat
  let symbolCount := (readWord context 1).toNat
  let packageCount := (readWord context 2).toNat
  let changedCount := (readWord context 3).toNat
  let allCount := (readWord context 4).toNat
  guard (packageCount > 0)
  let mut cursor := 5
  let (changed, afterChanged) ← readNatList context inputCount cursor changedCount fileCount
  cursor := afterChanged
  let (allFilesList, afterAll) ← readNatList context inputCount cursor allCount fileCount
  cursor := afterAll
  let mut files := Array.mkEmpty fileCount
  for _ in [:fileCount] do
    let (record, afterRecord) ← readFileRecord context inputCount cursor symbolCount packageCount
    files := files.push record
    cursor := afterRecord
  guard (cursor = inputCount)
  return { files := files, symbolCount := symbolCount, packageCount := packageCount,
           changed := changed, allFiles := allFilesList.toArray }

@[export kswiftk_lean_dependency_recompilation_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let some input := readInputData context inputCount.toNat | return failure
  let positions := dgAffectedPositions input.files input.symbolCount input.packageCount
    input.changed input.allFiles
  let mut written := 0
  for position in positions do
    writeWord context position.toUInt64
    written := written + 1
  return written.toUInt64

end ParserProofs.Runtime.DependencyRecompilationFFI

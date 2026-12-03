import ParserProofs.TopLevelFunctionReachability

/-!
FFI wrapper for top-level function reachability.

Input layout: `[nameCount, rootCount, candidateCount, rootName...,
  candidateRecord...]` where each candidate record is
`[name, occurrenceCount, occurrenceName...]`. Names are interned by Swift.
Output is the filtered list of omitted candidate positions.
-/
namespace ParserProofs.Runtime.TopLevelFunctionReachabilityFFI

open ParserProofs.TopLevelFunctionReachability

@[extern "kswiftk_lean_top_level_function_reachability_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_top_level_function_reachability_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readUnits (context : USize) (inputCount cursor count nameCount : Nat) :
    Option (Array TLRUnit × Nat) := do
  let mut units := Array.mkEmpty count
  let mut next := cursor
  for _ in [:count] do
    guard (next + 2 ≤ inputCount)
    let name := (readWord context next.toUInt64).toNat
    let occurrenceCount := (readWord context (next + 1).toUInt64).toNat
    guard (name < nameCount)
    next := next + 2
    guard (occurrenceCount ≤ inputCount - next)
    let mut occurrences : List Nat := []
    for _ in [:occurrenceCount] do
      let occurrence := (readWord context next.toUInt64).toNat
      guard (occurrence < nameCount)
      occurrences := occurrence :: occurrences
      next := next + 1
    units := units.push ({ name := name, occurrences := occurrences.reverse } : TLRUnit)
  return (units, next)

private def readRoots (context : USize) (inputCount cursor count nameCount : Nat) :
    Option (List Nat × Nat) := do
  guard (count ≤ inputCount - cursor)
  let mut roots : List Nat := []
  let mut next := cursor
  for _ in [:count] do
    let root := (readWord context next.toUInt64).toNat
    guard (root < nameCount)
    roots := root :: roots
    next := next + 1
  return (roots.reverse, next)

@[export kswiftk_lean_top_level_function_reachability_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 3 then
    return failure
  let nameCount := (readWord context 0).toNat
  let rootCount := (readWord context 1).toNat
  let candidateCount := (readWord context 2).toNat
  let some (roots, afterRoots) := readRoots context count 3 rootCount nameCount | return failure
  let some (units, afterUnits) := readUnits context count afterRoots candidateCount nameCount | return failure
  if afterUnits != count then
    return failure
  let omitted := tlrOmittedPositions nameCount roots units
  let mut written := 0
  for position in omitted do
    writeWord context position.toUInt64
    written := written + 1
  return written.toUInt64

end ParserProofs.Runtime.TopLevelFunctionReachabilityFFI

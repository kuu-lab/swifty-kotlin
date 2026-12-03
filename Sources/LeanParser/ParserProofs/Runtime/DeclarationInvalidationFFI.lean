import ParserProofs.DeclarationInvalidation

/-!
FFI wrapper for declaration invalidation.

Input layout: `[idCount, hashCount, currentCount, previousCount,
  currentRecord..., previousRecord...]` where each record is
`[id, signatureHash, bodyHash, referenceCount, reference...]`.
IDs and hash IDs are assigned by Swift. Output is the filtered list of current
declaration IDs.
-/
namespace ParserProofs.Runtime.DeclarationInvalidationFFI

open ParserProofs.DeclarationInvalidation

@[extern "kswiftk_lean_declaration_invalidation_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_declaration_invalidation_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readUnits (context : USize) (inputCount cursor count idCount hashCount : Nat) :
    Option (Array DIUnit × Nat) := do
  let mut units := Array.replicate idCount diAbsent
  let mut next := cursor
  for _ in [:count] do
    guard (next + 4 ≤ inputCount)
    let id := (readWord context next.toUInt64).toNat
    let signatureHash := (readWord context (next + 1).toUInt64).toNat
    let bodyHash := (readWord context (next + 2).toUInt64).toNat
    let referenceCount := (readWord context (next + 3).toUInt64).toNat
    guard (id < idCount)
    guard (signatureHash < hashCount)
    guard (bodyHash < hashCount)
    next := next + 4
    guard (referenceCount ≤ inputCount - next)
    let mut references : List Nat := []
    for _ in [:referenceCount] do
      let reference := (readWord context next.toUInt64).toNat
      guard (reference < idCount)
      references := reference :: references
      next := next + 1
    units := units.setIfInBounds id ({ present := true, signatureHash := signatureHash, bodyHash := bodyHash, references := references.reverse } : DIUnit)
  return (units, next)

@[export kswiftk_lean_declaration_invalidation_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 4 then
    return failure
  let idCount := (readWord context 0).toNat
  let hashCount := (readWord context 1).toNat
  let currentCount := (readWord context 2).toNat
  let previousCount := (readWord context 3).toNat
  let some (current, afterCurrent) := readUnits context count 4 currentCount idCount hashCount | return failure
  let some (previous, afterPrevious) := readUnits context count afterCurrent previousCount idCount hashCount | return failure
  if afterPrevious != count then
    return failure
  if current.size != previous.size then
    return failure
  let invalidated := diInvalidated current previous
  let mut written := 0
  for id in invalidated do
    writeWord context id.toUInt64
    written := written + 1
  return written.toUInt64

end ParserProofs.Runtime.DeclarationInvalidationFFI

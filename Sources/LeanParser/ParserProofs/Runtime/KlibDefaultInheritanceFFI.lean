import ParserProofs.KlibDefaultInheritance
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.KlibDefaultInheritanceFFI

open ParserProofs.KlibDefaultInheritance

private def missing : UInt64 := UInt64.ofNat (UInt64.size - 1)

@[export kswiftk_lean_klib_default_inheritance_compute]
def compute (context inputCount : USize) : IO Unit := do
  let read := fun index : Nat => LeanBatch.read context index.toUSize
  let nodeCount := (← read 0).toNat
  let rootCount := (← read 1).toNat
  let total := inputCount.toNat
  if total < 2 + rootCount + 5 * nodeCount then
    throw (IO.userError "Truncated KLIB default inheritance graph")
  let mut roots := Array.emptyWithCapacity rootCount
  for index in [2:2 + rootCount] do
    let root := (← read index).toNat
    if root >= nodeCount then
      throw (IO.userError "Invalid KLIB default inheritance root")
    roots := roots.push root
  let mut offset := 2 + rootCount
  let mut candidates := Array.emptyWithCapacity nodeCount
  let mut signatures := Array.emptyWithCapacity nodeCount
  for _ in [:nodeCount] do
    if offset + 5 > total then
      throw (IO.userError "Truncated KLIB default inheritance node")
    let arity ← read offset
    let flagCount := (← read (offset + 1)).toNat
    let hasDefault := (← read (offset + 2)) != 0
    let owner ← read (offset + 3)
    let count := (← read (offset + 4)).toNat
    offset := offset + 5
    if offset + count > total || (owner != missing && owner.toNat >= nodeCount) then
      throw (IO.userError "Invalid KLIB default inheritance node")
    let mut bases := []
    for index in [offset:offset + count] do
      let base := (← read index).toNat
      if base >= nodeCount then
        throw (IO.userError "Invalid KLIB default inheritance edge")
      bases := base :: bases
    offset := offset + count
    candidates := candidates.push bases.reverse
    signatures := signatures.push (if arity == missing then none else some {
      arity := arity.toNat, flagCount, hasDefault,
      knownOwner := if owner == missing then none else some owner.toNat
    })
  if offset != total then
    throw (IO.userError "Trailing KLIB default inheritance input")
  for owner in plan candidates signatures roots do
    LeanBatch.append context (owner.map UInt64.ofNat |>.getD missing)

end ParserProofs.Runtime.KlibDefaultInheritanceFFI

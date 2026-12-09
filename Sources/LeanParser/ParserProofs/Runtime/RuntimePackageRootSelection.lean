import ParserProofs.RuntimePackageRootSelection

namespace ParserProofs.Runtime.RuntimePackageRootSelection

open ParserProofs.RuntimePackageRootSelection

@[extern "kswiftk_lean_runtime_package_root_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_runtime_package_root_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readCandidates (context : USize) (count : Nat) : Option (Array Candidate) := do
  let mut candidates := Array.mkEmpty count
  for position in [:count] do
    let base := 3 + position * 2
    candidates := candidates.push {
      origin := (readWord context base.toUInt64).toNat
      status := (readWord context (base + 1).toUInt64).toNat
    }
  return candidates

private def writePlan (context : USize) (plan : Array Nat) : IO Unit := do
  for word in plan do
    writeWord context word.toUInt64

@[export kswiftk_lean_runtime_package_root_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then
    return failure
  let operation := (readWord context 0).toNat
  if operation == 0 then
    if count != 2 then return failure
    let hasExecutable := readWord context 1
    if hasExecutable > 1 then return failure
    let order := searchOrder (hasExecutable == 1)
    let plan := #[order.size] ++ order
    writePlan context plan
    return plan.size.toUInt64
  if operation != 1 || count < 3 then return failure
  let isOverride := readWord context 1
  if isOverride > 1 then return failure
  let candidateCount := (readWord context 2).toNat
  if count != 3 + candidateCount * 2 then return failure
  let some candidates := readCandidates context candidateCount | return failure
  let plan := select (isOverride == 1) candidates
  if plan.size != 2 then return failure
  writePlan context plan
  return 2

end ParserProofs.Runtime.RuntimePackageRootSelection

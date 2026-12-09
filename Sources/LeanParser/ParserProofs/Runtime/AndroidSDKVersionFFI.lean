import ParserProofs.AndroidSDKVersion

/-!
Word-plan FFI for Android SDK version decisions.
Input layout: `[operation, leftByteCount, rightByteCount, left bytes..., right
bytes...]` with one UTF-8 byte per word. Operation 0 is platform matching;
operation 1 is strict ascending order. Output is one boolean word.

Operation 2 input: `[2, hasRequest, candidateCount, candidates...]`, with each
candidate encoded as `[matchesRequest, byteCount, bytes...]`. Output is
`[0]` for an installed request, `[1, installedIndices...]` for a missing
request, `[2, fallbackIndex, probeIndices...]` for automatic probing, or
`[3]` for an empty automatic selection.

Operation 3 input: `[3, executableIndexOrMaxWord, fallbackIndex]`. Output is
the selected index.
-/

namespace ParserProofs.Runtime.AndroidSDKVersionFFI

open ParserProofs.AndroidSDKVersion

@[extern "kswiftk_lean_word_plan_read_input"]
opaque avReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque avWriteOutput (context : USize) (index value : UInt64) : IO Unit

def avReadBytes (context : USize) (start count : Nat) : IO (Option AVBytes) := do
  let mut bytes : Array UInt8 := #[]
  let mut valid := true
  for offset in [0:count] do
    let word := avReadInput context (start + offset).toUInt64
    if word.toNat <= 255 then
      bytes := bytes.push word.toUInt8
    else
      valid := false
  if valid then
    return some bytes.toList
  return none

private def failure : UInt64 := 18446744073709551615

private def avComputeBuildToolsPlan (context : USize) (inputCount : Nat) : IO UInt64 := do
  let hasRequest := avReadInput context 1
  let count := (avReadInput context 2).toNat
  if hasRequest > 1 || 3 + 2 * count > inputCount then
    return failure
  let mut candidates : Array BuildToolsCandidate := #[]
  let mut offset := 3
  for _ in [0:count] do
    if offset + 2 > inputCount then
      return failure
    let matchesRequest := avReadInput context offset.toUInt64
    let byteCount := (avReadInput context (offset + 1).toUInt64).toNat
    if matchesRequest > hasRequest || offset + 2 + byteCount > inputCount then
      return failure
    let some bytes ← avReadBytes context (offset + 2) byteCount | return failure
    candidates := candidates.push ⟨bytes, matchesRequest == 1⟩
    offset := offset + 2 + byteCount
  if offset != inputCount then
    return failure
  let output : List Nat := match avBuildToolsPlan (hasRequest == 1) candidates.toList with
    | .useRequested => [0]
    | .missingRequested installed => 1 :: installed
    | .probe order fallback => 2 :: fallback :: order
    | .empty => [3]
  for (word, index) in output.zipIdx do
    avWriteOutput context index.toUInt64 word.toUInt64
  return output.length.toUInt64

@[export kswiftk_lean_android_sdk_version_compute]
def avCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat < 3 then
    return failure
  let operation := avReadInput context 0
  if operation == 2 then
    return ← avComputeBuildToolsPlan context inputCount.toNat
  if operation == 3 && inputCount == 3 then
    let observed := avReadInput context 1
    let executable := if observed == failure then none else some observed.toNat
    let selected := avBuildToolsSelection executable (avReadInput context 2).toNat
    avWriteOutput context 0 selected.toUInt64
    return 1
  if operation > 1 then
    return failure
  let leftCount := (avReadInput context 1).toNat
  let rightCount := (avReadInput context 2).toNat
  if inputCount.toNat != 3 + leftCount + rightCount then
    return failure
  let some left ← avReadBytes context 3 leftCount | return failure
  let some right ← avReadBytes context (3 + leftCount) rightCount | return failure
  let decision :=
    if operation == 0 then
      avPlatformVersionMatches left right
    else
      avVersionAscending left right
  avWriteOutput context 0 (if decision then 1 else 0)
  return 1

end ParserProofs.Runtime.AndroidSDKVersionFFI

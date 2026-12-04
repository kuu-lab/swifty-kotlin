import ParserProofs.AndroidSDKVersion

/-!
Word-plan FFI for Android SDK version decisions.
Input layout: `[operation, leftByteCount, rightByteCount, left bytes..., right
bytes...]` with one UTF-8 byte per word. Operation 0 is platform matching;
operation 1 is strict ascending order. Output is one boolean word.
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

@[export kswiftk_lean_android_sdk_version_compute]
def avCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount.toNat < 3 then
    return failure
  let operation := (avReadInput context 0).toNat
  let leftCount := (avReadInput context 1).toNat
  let rightCount := (avReadInput context 2).toNat
  if inputCount.toNat != 3 + leftCount + rightCount then
    return failure
  let some left ← avReadBytes context 3 leftCount | return failure
  let some right ← avReadBytes context (3 + leftCount) rightCount | return failure
  let decision :=
    if operation == 0 then
      avPlatformVersionMatches left right
    else if operation == 1 then
      avVersionAscending left right
    else
      false
  if operation > 1 then
    return failure
  avWriteOutput context 0 (if decision then 1 else 0)
  return 1

end ParserProofs.Runtime.AndroidSDKVersionFFI

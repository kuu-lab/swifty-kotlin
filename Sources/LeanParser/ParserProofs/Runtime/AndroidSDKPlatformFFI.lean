import ParserProofs.AndroidSDKPlatform
import ParserProofs.Runtime.AndroidSDKVersionFFI

namespace ParserProofs.Runtime.AndroidSDKPlatformFFI

open ParserProofs.AndroidSDKVersion
open ParserProofs.AndroidSDKPlatform
open ParserProofs.Runtime.AndroidSDKVersionFFI (avReadBytes avReadInput avWriteOutput)

/-!
Input words: `[requestPresent, candidateCount, (byteCount, candidateBytes...)..., requestBytes...]`.
Output words: `[0]` for empty, `[1, index]` for selected, or
`[2, installedIndices...]` for a missing request. Indices use input order.
-/

@[export kswiftk_lean_android_sdk_platform_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then
    return failure
  let requestPresent := avReadInput context 0
  let candidateCount := (avReadInput context 1).toNat
  if requestPresent > 1 || candidateCount > count - 2 then
    return failure
  let mut cursor := 2
  let mut versions : Array AVBytes := #[]
  for _ in [0:candidateCount] do
    if cursor >= count then
      return failure
    let length := (avReadInput context cursor.toUInt64).toNat
    cursor := cursor + 1
    if length > count - cursor then
      return failure
    let some version ← avReadBytes context cursor length | return failure
    versions := versions.push version
    cursor := cursor + length
  let mut requested := none
  if requestPresent == 1 then
    let some version ← avReadBytes context cursor (count - cursor) | return failure
    requested := some version
  else if cursor != count then
    return failure
  match select versions.toList requested with
  | .empty =>
    avWriteOutput context 0 0
    return 1
  | .selected index =>
    avWriteOutput context 0 1
    avWriteOutput context 1 index.toUInt64
    return 2
  | .requestedMissing installed =>
    avWriteOutput context 0 2
    for (index, offset) in installed.zipIdx do
      avWriteOutput context (offset + 1).toUInt64 index.toUInt64
    return (installed.length + 1).toUInt64

end ParserProofs.Runtime.AndroidSDKPlatformFFI

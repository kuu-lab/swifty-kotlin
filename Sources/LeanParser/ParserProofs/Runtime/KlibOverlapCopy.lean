/-
Record-shaped DEFLATE overlap-copy plan for the generated scan binding.
Input words are the output window bytes with length/distance/outputLimit as
fixed parameters. Output mirrors the hand-written layout exactly:
[0, appendedCount, appended...] on success, [errorCode] on failure,
empty array when the input words are not byte-sized.
-/
import ParserProofs.KlibOverlapCopy

namespace ParserProofs.Runtime.KlibOverlapCopy

open ParserProofs.KlibOverlapCopy

structure Input where
  words : Array UInt64
  length : UInt64
  distance : UInt64
  outputLimit : UInt64

structure Result where
  output : Array UInt64

private def errorCode : OcError → UInt64
  | .distanceExceedsOutput => 1
  | .outputLimit => 2

-- @describe word
def run (input : Input) : Result :=
  if input.words.any (·.toNat > 255) then ⟨#[]⟩ else
  let bytes := input.words.map (·.toNat)
  match ocPlan input.length.toNat input.distance.toNat input.outputLimit.toNat bytes with
  | .success appended =>
    ⟨([0, UInt64.ofNat appended.size] ++ appended.toList.map UInt64.ofNat).toArray⟩
  | .error error =>
    ⟨#[errorCode error]⟩

end ParserProofs.Runtime.KlibOverlapCopy

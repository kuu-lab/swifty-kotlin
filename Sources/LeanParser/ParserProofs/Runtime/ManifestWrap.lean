/-
Record-shaped manifest wrapping for the generated scan binding.
-/
import ParserProofs.ArchivePackagingPlans

namespace ParserProofs.Runtime.ManifestWrap

open ParserProofs

structure Input where
  bytes : Array UInt64
  hasMain : UInt64

structure Result where
  manifest : Array UInt64

private def buildManifestFast (bytes : Array Nat) (hasMain : Bool) : Array Nat := Id.run do
  let mut out : Array Nat := mwVersionHeader.toArray
  if hasMain && !bytes.isEmpty then
    let total := bytes.size
    let mut offset : Nat := 0
    while offset < total do
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunkEnd := min total (offset + take)
      if !isFirst then
        out := out.push 32
      for i in [offset:chunkEnd] do
        out := out.push bytes[i]!
      out := out.push 13
      out := out.push 10
      offset := chunkEnd
  out := out.push 13
  out := out.push 10
  return out

-- @describe word
def run (input : Input) : Result :=
  let bytes := input.bytes.map UInt64.toNat
  let manifest := buildManifestFast bytes (input.hasMain != 0)
  ⟨manifest.foldl (fun acc b => acc.push (UInt64.ofNat b)) #[]⟩

end ParserProofs.Runtime.ManifestWrap

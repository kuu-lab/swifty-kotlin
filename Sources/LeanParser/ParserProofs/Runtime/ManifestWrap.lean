/-
Record-shaped manifest wrapping for the generated scan binding.
-/
import ParserProofs.ManifestWrap

namespace ParserProofs.Runtime.ManifestWrap

open ParserProofs

structure Input where
  bytes : Array UInt64
  hasMain : UInt64

structure Result where
  manifest : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let manifest := mwManifest (input.bytes.toList.map UInt64.toNat) (input.hasMain != 0)
  ⟨manifest.foldl (fun acc b => acc.push (UInt64.ofNat b)) #[]⟩

end ParserProofs.Runtime.ManifestWrap

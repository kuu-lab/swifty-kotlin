/-
Row-shaped extension shadow filter for the generated word binding.
Input is the flat row encoding: nine words per candidate — symbol identity
token, fully-qualified-name token, receiver token, parameter-list token,
return-type token, type-parameter arity, suspend flag, bundled-provenance
flag, and signature-presence flag. A word count that is not a multiple of
the row width is invalid and yields valid = 0.
-/
import ParserProofs.ExtensionShadowFilter

namespace ParserProofs.Runtime.ExtensionShadowFilterScan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  indices : Array UInt64

private def inputAt (words : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < words.size then words[index] else 0

private def rowAt (words : Array UInt64) (row : Nat) :
    ParserProofs.ExtensionShadowFilter.ShadowCandidate :=
  let base := row * 9
  { id := (inputAt words base).toNat
    fqName := (inputAt words (base + 1)).toNat
    receiver := (inputAt words (base + 2)).toNat
    params := (inputAt words (base + 3)).toNat
    returnType := (inputAt words (base + 4)).toNat
    typeParamArity := (inputAt words (base + 5)).toNat
    isSuspend := inputAt words (base + 6) != 0
    isBundled := inputAt words (base + 7) != 0
    signaturePresent := inputAt words (base + 8) != 0 }

private def decodeRows (words : Array UInt64) (count : Nat) :
    List ParserProofs.ExtensionShadowFilter.ShadowCandidate :=
  (List.range count).map fun row => rowAt words row

-- @describe word
def run (input : Input) : Result :=
  if input.words.size % 9 != 0 then ⟨0, #[]⟩ else
  let count := input.words.size / 9
  let candidates := decodeRows input.words count
  let indices := ParserProofs.ExtensionShadowFilter.survivorIndices candidates
  ⟨1, (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.ExtensionShadowFilterScan

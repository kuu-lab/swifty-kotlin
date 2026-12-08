/-
Record-shaped Java properties parse for the generated scan binding.
Input words are UTF-16 code units; the trailing output array reproduces the
legacy encoding: [0, pairCount, (keyLen, key..., valueLen, value...)...] or [1]
for a malformed Unicode escape.
-/
import ParserProofs.JavaProperties

namespace ParserProofs.Runtime.JavaProperties

open ParserProofs.JavaProperties

structure Input where
  units : Array UInt64

structure Result where
  words : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let units := input.units.toList
  if units.any (· > 65535) then
    ⟨#[1]⟩
  else
    match javaPropertiesParse (units.map UInt64.toNat) with
    | .ok properties =>
      ⟨((javaPropertiesEncodePairs properties).map UInt64.ofNat).toArray⟩
    | .error .malformedUnicodeEscape =>
      ⟨#[1]⟩

end ParserProofs.Runtime.JavaProperties

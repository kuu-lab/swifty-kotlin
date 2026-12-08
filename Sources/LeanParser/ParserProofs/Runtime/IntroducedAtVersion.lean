/-
Byte-array @IntroducedAt version comparison for the generated word binding.
-/
import ParserProofs.IntroducedAtVersion

namespace ParserProofs.Runtime.IntroducedAtVersion

structure ScanInput where
  bytes : ByteArray
  leftLength : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let leftLength := input.leftLength.toNat
  let bytes := input.bytes.toList
  let left := bytes.take leftLength
  let right := bytes.drop leftLength
  let ordering := ParserProofs.IntroducedAtVersion.compareVersions left right
  let encoded : UInt64 := if ordering < 0 then 0 else if ordering > 0 then 2 else 1
  ⟨#[encoded]⟩

end ParserProofs.Runtime.IntroducedAtVersion

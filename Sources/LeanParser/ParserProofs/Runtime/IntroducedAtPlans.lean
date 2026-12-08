/-
Byte-array @IntroducedAt overload planning for the generated word binding.
-/
import ParserProofs.IntroducedAtPlans

namespace ParserProofs.Runtime.IntroducedAtPlans

structure ScanInput where
  bytes : ByteArray
  parameterCount : UInt64
  versionCount : UInt64
  hasJvmOverloads : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let parameterCount := input.parameterCount.toNat
  let logicalBytes := (input.bytes.toList).take (parameterCount * 3)
  let params := ParserProofs.IntroducedAtPlans.parseParams logicalBytes parameterCount
  let words : List UInt64 := (ParserProofs.IntroducedAtPlans.encodeOverloadPlans params input.versionCount.toNat (input.hasJvmOverloads != 0)).map UInt64.ofNat
  ⟨words.toArray⟩

end ParserProofs.Runtime.IntroducedAtPlans

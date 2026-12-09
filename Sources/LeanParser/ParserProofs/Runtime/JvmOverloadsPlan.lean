/-
Byte-array @JvmOverloads parameter planning for the generated word binding.
-/
import ParserProofs.JvmOverloadsPlan

namespace ParserProofs.Runtime.JvmOverloadsPlan

structure ScanInput where
  bytes : ByteArray
  parameterCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words : List UInt64 := (ParserProofs.JvmOverloadsPlan.encodeOverloadPlans ((input.bytes.toList).take input.parameterCount.toNat)).map UInt64.ofNat
  ⟨words.toArray⟩

end ParserProofs.Runtime.JvmOverloadsPlan

/-
Byte-array Maven version encoding for the generated word binding.
The input is the raw UTF-8 spelling; output words use the comparator's
self-delimiting part encoding (zero plus a numeric value, or a byte count
followed by lowercase NFC UTF-8 bytes).
-/
import ParserProofs.MavenVersion

set_option warningAsError true

namespace ParserProofs.Runtime.MavenVersionScan

open ParserProofs.MavenVersion

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match String.fromUTF8? input.bytes with
  | some version => ⟨((encodedVersionWords version).map UInt64.ofNat).toArray⟩
  | none => ⟨#[]⟩

end ParserProofs.Runtime.MavenVersionScan

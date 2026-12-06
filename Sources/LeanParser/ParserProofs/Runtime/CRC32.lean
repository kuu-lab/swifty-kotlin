/-
Record-shaped CRC-32 checksum for the generated scan binding.
-/
import ParserProofs.CRC32

namespace ParserProofs.Runtime.CRC32

open ParserProofs

structure Input where
  bytes : ByteArray

structure Result where
  checksum : UInt64

def run (input : Input) : Result :=
  ⟨(crc32 input.bytes.toList).toUInt64⟩

end ParserProofs.Runtime.CRC32

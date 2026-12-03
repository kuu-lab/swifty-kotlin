/-!
# CRC-32 (KUU-4950)

Bit-level reference specification of the reflected-polynomial `0xEDB88320`
CRC-32 used by both `ZipArchive.crc32` (8-byte block table) and
`JVMJarArchive.crc32` (bitwise loop). One Lean implementation feeds both
call sites. Proved properties (by evaluation in `ParserProofs.Tests`):
the standard check value, empty input, and split-continuation equivalence.
-/

namespace ParserProofs

/-- One bit step of the reflected update. -/
def crc32BitStep (crc : UInt32) : UInt32 :=
  if crc &&& 1 == 0 then crc >>> 1 else (crc >>> 1) ^^^ 0xEDB88320

/-- One byte step: xor the byte into the low bits, then 8 bit steps. -/
def crc32ByteStep (crc : UInt32) (byte : UInt8) : UInt32 :=
  let start := crc ^^^ (UInt32.ofNat byte.toNat)
  let step1 := crc32BitStep start
  let step2 := crc32BitStep step1
  let step3 := crc32BitStep step2
  let step4 := crc32BitStep step3
  let step5 := crc32BitStep step4
  let step6 := crc32BitStep step5
  let step7 := crc32BitStep step6
  crc32BitStep step7

/-- Running update over a byte list, continuing from a prior state. -/
def crc32Update (state : UInt32) : List UInt8 → UInt32
  | [] => state
  | b :: rest => crc32Update (crc32ByteStep state b) rest

/-- Full checksum: seed `0xFFFFFFFF`, complement at the end. -/
def crc32 (bytes : List UInt8) : UInt32 :=
  ~~~(crc32Update 0xFFFFFFFF bytes)

end ParserProofs

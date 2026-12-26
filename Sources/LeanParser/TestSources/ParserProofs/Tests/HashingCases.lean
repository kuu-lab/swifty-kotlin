import ParserProofs.Hashing
import ParserProofs.Runtime.HashingRuntime
import ParserProofs.Runtime.DescriptionTransport

section

/-! ## CRC32 -/

namespace ParserProofs.Tests

open ParserProofs

def bytes (s : String) : List UInt8 := s.toList.map (fun c => UInt8.ofNat c.toNat)

-- empty input is zero.
example : crc32 [] = 0 := by decide

-- the standard check value: CRC-32 of "123456789" is 0xCBF43926.
example : crc32 (bytes "123456789") = 0xCBF43926 := by decide +kernel

-- single byte: CRC-32 of "a" is 0xE8B7BE43.
example : crc32 (bytes "a") = 0xE8B7BE43 := by decide

-- split continuation: processing in two chunks equals one pass (all split points).
example : (List.range 10).all (fun n =>
    crc32Update 0xFFFFFFFF (bytes "123456789") ==
    crc32Update (crc32Update 0xFFFFFFFF ((bytes "123456789").take n)) ((bytes "123456789").drop n)) = true := by
  decide +kernel

-- split at 7/8/9 byte boundaries with complement.
example : crc32 (bytes "1234567") =
    ~~~(crc32Update (crc32Update 0xFFFFFFFF (bytes "1234")) (bytes "567")) := by decide +kernel

-- 7, 8, 9-byte known values (cross-checked with zlib).
example : crc32 (bytes "1234567") = 0x5003699F := by decide +kernel
example : crc32 (bytes "12345678") = 0x9AE0DAAF := by decide +kernel

-- binary bytes including zero.
example : crc32 [0, 0, 0, 0] = 0x2144DF1C := by decide +kernel

end ParserProofs.Tests

end

section

/-! ## Content-addressed key word reader -/

namespace ParserProofs.Tests.ContentAddressedKeyReadWire

open ParserProofs.Runtime.ContentAddressedKey

private def readRow (bytes : Array UInt8) (count : UInt64) : Bool × UInt64 × Array UInt64 :=
  let result := run ⟨ByteArray.mk bytes, count⟩
  (result.valid, result.byteCount, result.packedBytes)

-- Read the header at each actual offset, with strict frame and count bounds.
#guard readRow #[1, 0, 0, 0, 0, 0, 0, 0, 97] 1 == (true, 3, #[0x613a31])
#guard readRow #[0, 0, 0, 0, 0, 0, 0] 1 == (false, 0, #[])
#guard readRow #[1, 0, 0, 0, 0, 0, 0, 0] 1 == (false, 0, #[])
#guard readRow #[0, 0, 0, 0, 0, 0, 0, 128] 1 == (false, 0, #[])
#guard readRow #[0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 98] 2 ==
  (true, 5, #[0x623a313a30])
#guard readRow #[0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0] 2 ==
  (false, 0, #[])
#guard readRow #[0] 0 == (false, 0, #[])
#guard ((readRow (#[0, 1, 0, 0, 0, 0, 0, 0] ++ Array.replicate 256 97) 1).2.1) == 260

end ParserProofs.Tests.ContentAddressedKeyReadWire

end

section

/-! ## FNV1a64 -/

namespace ParserProofs.Tests.FNV1a64

open ParserProofs.FNV1a64

example : fnv1a64 offsetBasis #[] = 0xcbf29ce484222325 := by decide
example : fnv1a64 offsetBasis "a".toUTF8.data = 0xaf63dc4c8601ec8c := by decide
example : fnv1a64 offsetBasis "hello".toUTF8.data = 0xa430d84680aabd0b := by decide
example : fnv1a64 offsetBasis "é".toUTF8.data = 0x0ac21707b7181e01 := by decide
example : fnv1a64 offsetBasis "🍣".toUTF8.data = 0xff468238753ed62c := by decide
example : fnv1a64 offsetBasis "leading-zero-200".toUTF8.data = 0x0fc5ecb561a3e7f9 := by decide
example : fnv1a64 offsetBasis "example.Foo".toUTF8.data = 0x27a0a962a1eb591f := by decide
example : fnv1a64 offsetBasis "kk_closure_obj_2".toUTF8.data = 0xde13bc6df1fb6cde := by decide
example : fnv1a64 offsetBasis "unsafe/name with spaces".toUTF8.data = 0x78014f5f2c42f088 := by decide

example :
    fnv1a64 offsetBasis (("__bundled_src/Δ.kt".toUTF8.data ++ #[0x00, 0xFF]) ++ "KSwiftK".toUTF8.data) =
      0xf7ee940f3114043a := by
  decide

example : hashPacked offsetBasis 0 #[] = 0xcbf29ce484222325 := by decide
example : hashPacked offsetBasis 1 #[0x61] = 0xaf63dc4c8601ec8c := by decide
example : hashPacked offsetBasis 5 #[0x6f6c6c6568] = 0xa430d84680aabd0b := by decide
example : hashPacked offsetBasis 2 #[0xa9c3] = 0x0ac21707b7181e01 := by decide
example : hashPacked offsetBasis 4 #[0xa38d9ff0] = 0xff468238753ed62c := by decide
example :
    hashPacked offsetBasis 16 #[0x2d676e696461656c, 0x3030322d6f72657a] =
      0x0fc5ecb561a3e7f9 := by
  decide

end ParserProofs.Tests.FNV1a64

end

section

/-! ## FingerprintIDNormalization -/

namespace ParserProofs.Tests.FingerprintIDNormalization

open ParserProofs.FingerprintIDNormalization

-- Runtime row encoding preserves first occurrence numbering, including separate label IDs.
private def fingerprintWire (raw : List UInt32) (exprCount labelCount : UInt64) : Array UInt64 :=
  let bytes := raw.foldl (fun out x =>
    out ++ ((ParserProofs.Runtime.DescriptionTransport.pushU64LE ByteArray.empty x.toNat).extract 0 4)) ByteArray.empty
  (ParserProofs.Runtime.FingerprintIDNormalization.run ⟨bytes, exprCount, labelCount⟩).words

#guard fingerprintWire [7, 9, 7] 3 0 == #[3, 0, 0, 0, 1, 0, 1, 1, 0, 0, 0]
#guard fingerprintWire [7, 7] 1 1 == #[1, 1, 0, 0, 1, 0, 1]
#guard fingerprintWire [0xFFFFFFFF, 7, 7] 3 0 == #[3, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0]
#guard fingerprintWire [0xFFFFFFFF, 0xFFFFFFFF] 0 2 == #[0, 2, 0, 1, 0, 0]
#guard fingerprintWire [9, 8, 9, 7] 0 4 == #[0, 4, 0, 1, 1, 1, 0, 0, 2, 1]
-- Truncated expression/label rows retain headers and earlier complete rows.
#guard fingerprintWire [5] 2 1 == #[2, 1, 0, 0, 1]
#guard fingerprintWire [5, 7] 1 2 == #[1, 2, 0, 0, 1, 0, 1]

example : normalize [7, 9, 7] [] = ⟨[⟨false,0,true⟩, ⟨false,1,true⟩, ⟨false,0,false⟩], []⟩ := by decide
example : normalize [5] [5] = ⟨[⟨false,0,true⟩], [⟨0,true⟩]⟩ := by decide
example : normalize [4294967295, 3, 4294967295, 3] [] =
    ⟨[⟨true,0,false⟩, ⟨false,0,true⟩, ⟨true,0,false⟩, ⟨false,0,false⟩], []⟩ := by decide
example : normalize [] [2, 4, 2] = ⟨[], [⟨0,true⟩, ⟨1,true⟩, ⟨0,false⟩]⟩ := by decide

end ParserProofs.Tests.FingerprintIDNormalization

end

section

/-! ## Content-addressed key byte packing -/

namespace ParserProofs.Tests.ContentAddressedKeyWire

open ParserProofs.Runtime.ContentAddressedKey
open ParserProofs.Runtime.DescriptionTransport (pushU64LE)

private def frame (parts : List ByteArray) : ByteArray :=
  parts.foldl (fun out part => pushU64LE out part.size ++ part) ByteArray.empty

private def empty := run ⟨ByteArray.empty, 0⟩
private def emptyPart := run ⟨frame [ByteArray.empty], 1⟩
private def exactWord := run ⟨frame ["abcdef".toUTF8], 1⟩
private def partialWord := run ⟨frame ["abcdefg".toUTF8], 1⟩
private def binary := run ⟨frame [ByteArray.empty, ByteArray.mk #[0xFF]], 2⟩
private def trailing := run ⟨frame ["abc".toUTF8] ++ ByteArray.mk #[0], 1⟩

#guard empty.valid && empty.byteCount == 0 && empty.packedBytes.isEmpty
#guard emptyPart.valid && emptyPart.byteCount == 2 && emptyPart.packedBytes == #[0x3A30]
#guard exactWord.valid && exactWord.byteCount == 8 && exactWord.packedBytes == #[0x6665646362613A36]
#guard partialWord.valid && partialWord.byteCount == 9 && partialWord.packedBytes == #[0x6665646362613A37, 0x67]
#guard binary.valid && binary.byteCount == 5 && binary.packedBytes == #[0xFF3A313A30]
#guard !trailing.valid && trailing.byteCount == 0 && trailing.packedBytes.isEmpty
#guard !(run ⟨pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF, 1⟩).valid

end ParserProofs.Tests.ContentAddressedKeyWire

end

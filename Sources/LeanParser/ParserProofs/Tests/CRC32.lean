import ParserProofs.Hashing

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

import ParserProofs.Runtime.ProtoFixed64

namespace ParserProofs.Tests.ProtoFixed64

open ParserProofs.Runtime.ProtoFixed64

private def scan (bytes : Array UInt8) (offset : UInt64) : UInt8 × UInt64 × UInt64 :=
  let result := run ⟨ByteArray.mk bytes, offset⟩
  (result.outcome, result.consumed, result.value)

example : scan #[0x08, 0x07, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01] 0 =
    (0, 8, 0x0102030405060708) := by native_decide

example : scan #[0xff, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x80, 0xff] 1 =
    (0, 8, 0x8007060504030201) := by native_decide

example : scan #[0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff] 0 =
    (0, 8, 0xffffffffffffffff) := by native_decide

example : scan #[0, 0, 0, 0, 0, 0, 0, 0] 0 = (0, 8, 0) := by native_decide
example : scan #[0, 0, 0, 0, 0, 0, 0, 0] 1 = (1, 0, 0) := by native_decide
example : scan #[0] 1 = (1, 0, 0) := by native_decide
example : scan #[0] 2 = (2, 0, 0) := by native_decide
example : scan #[] 0xffffffffffffffff = (2, 0, 0) := by native_decide

end ParserProofs.Tests.ProtoFixed64

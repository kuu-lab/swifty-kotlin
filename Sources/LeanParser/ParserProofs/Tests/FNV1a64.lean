import ParserProofs.FNV1a64

namespace ParserProofs.Tests.FNV1a64

open ParserProofs.FNV1a64

example : fnv1a64 offsetBasis #[] = 0xcbf29ce484222325 := by native_decide
example : fnv1a64 offsetBasis "a".toUTF8.data = 0xaf63dc4c8601ec8c := by native_decide
example : fnv1a64 offsetBasis "hello".toUTF8.data = 0xa430d84680aabd0b := by native_decide
example : fnv1a64 offsetBasis "é".toUTF8.data = 0x0ac21707b7181e01 := by native_decide
example : fnv1a64 offsetBasis "🍣".toUTF8.data = 0xff468238753ed62c := by native_decide
example : fnv1a64 offsetBasis "leading-zero-200".toUTF8.data = 0x0fc5ecb561a3e7f9 := by native_decide

example :
    fnv1a64 offsetBasis (("__bundled_src/Δ.kt".toUTF8.data ++ #[0x00, 0xFF]) ++ "KSwiftK".toUTF8.data) =
      0xf7ee940f3114043a := by
  native_decide

end ParserProofs.Tests.FNV1a64

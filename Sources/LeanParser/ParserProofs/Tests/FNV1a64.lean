import ParserProofs.Hashing

namespace ParserProofs.Tests.FNV1a64

open ParserProofs.FNV1a64

example : fnv1a64 offsetBasis #[] = 0xcbf29ce484222325 := by native_decide
example : fnv1a64 offsetBasis "a".toUTF8.data = 0xaf63dc4c8601ec8c := by native_decide
example : fnv1a64 offsetBasis "hello".toUTF8.data = 0xa430d84680aabd0b := by native_decide
example : fnv1a64 offsetBasis "é".toUTF8.data = 0x0ac21707b7181e01 := by native_decide
example : fnv1a64 offsetBasis "🍣".toUTF8.data = 0xff468238753ed62c := by native_decide
example : fnv1a64 offsetBasis "leading-zero-200".toUTF8.data = 0x0fc5ecb561a3e7f9 := by native_decide
example : fnv1a64 offsetBasis "example.Foo".toUTF8.data = 0x27a0a962a1eb591f := by native_decide
example : fnv1a64 offsetBasis "kk_closure_obj_2".toUTF8.data = 0xde13bc6df1fb6cde := by native_decide
example : fnv1a64 offsetBasis "unsafe/name with spaces".toUTF8.data = 0x78014f5f2c42f088 := by native_decide

example :
    fnv1a64 offsetBasis (("__bundled_src/Δ.kt".toUTF8.data ++ #[0x00, 0xFF]) ++ "KSwiftK".toUTF8.data) =
      0xf7ee940f3114043a := by
  native_decide

example : hashPacked offsetBasis 0 #[] = 0xcbf29ce484222325 := by native_decide
example : hashPacked offsetBasis 1 #[0x61] = 0xaf63dc4c8601ec8c := by native_decide
example : hashPacked offsetBasis 5 #[0x6f6c6c6568] = 0xa430d84680aabd0b := by native_decide
example : hashPacked offsetBasis 2 #[0xa9c3] = 0x0ac21707b7181e01 := by native_decide
example : hashPacked offsetBasis 4 #[0xa38d9ff0] = 0xff468238753ed62c := by native_decide
example :
    hashPacked offsetBasis 16 #[0x2d676e696461656c, 0x3030322d6f72657a] =
      0x0fc5ecb561a3e7f9 := by
  native_decide

end ParserProofs.Tests.FNV1a64

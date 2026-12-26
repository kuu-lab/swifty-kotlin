#if canImport(Testing)
  import Testing
  @testable import Runtime

  @Suite
  struct RuntimeJavaCharacterNumericTests {
    @Test func allCodePointsMatchPinnedJDK21() {
      var hash: UInt64 = 14_695_981_039_346_656_037
      for point in 0...0x10FFFF {
        let bits = UInt32(bitPattern: Int32(__kk_char_numeric_value(point)))
        for shift in stride(from: 0, to: 32, by: 8) {
          hash ^= UInt64(UInt8(truncatingIfNeeded: bits >> shift))
          hash &*= 1_099_511_628_211
        }
      }
      #expect(hash == 0x5DFA_A772_FAC6_6C59)
      #expect(__kk_char_numeric_value(-1) == -1)
      #expect(__kk_char_numeric_value(0x110000) == -1)
      #expect(__kk_char_numeric_value(Int.max) == -1)
    }
  }
#endif

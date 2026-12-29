// STDLIB-TEXT-PROP-009: Char.isJavaIdentifierPart runtime tests
// Tests that kk_char_isJavaIdentifierPart matches java.lang.Character.isJavaIdentifierPart semantics.

#if canImport(Testing)
import Testing
@testable import Runtime

@Suite
struct RuntimeCharIsJavaIdentifierPartTests {

    private func boolValue(_ raw: Int) -> Bool {
        kk_unbox_bool(raw) != 0
    }

    private func scalar(_ ch: Character) -> Int {
        Int(ch.unicodeScalars.first?.value ?? 0)
    }

    // MARK: - Letters (always valid identifier parts)

    @Test
    func testLetterIsIdentifierPart() {
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("A"))))
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("z"))))
    }

    @Test
    func testUnicodeLetterIsIdentifierPart() {
        // U+00E9 'é' - lowercase letter
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x00E9)))
        // U+4E2D '中' - CJK ideograph (other letter)
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x4E2D)))
    }

    // MARK: - Digits (valid identifier parts)

    @Test
    func testDecimalDigitIsIdentifierPart() {
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("0"))))
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("9"))))
    }

    // MARK: - Connector punctuation (underscore etc.)

    @Test
    func testUnderscoreIsIdentifierPart() {
        // '_' is connector punctuation (Pc)
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("_"))))
    }

    // MARK: - Currency symbols

    @Test
    func testDollarSignIsIdentifierPart() {
        // '$' is currency symbol (Sc)
        #expect(boolValue(kk_char_isJavaIdentifierPart(scalar("$"))))
    }

    // MARK: - Characters that are NOT identifier parts

    @Test
    func testSpaceIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isJavaIdentifierPart(scalar(" "))))
    }

    @Test
    func testPlusIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isJavaIdentifierPart(scalar("+"))))
    }

    @Test
    func testAtSignIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isJavaIdentifierPart(scalar("@"))))
    }

    @Test
    func testPeriodIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isJavaIdentifierPart(scalar("."))))
    }

    // MARK: - Identifier-ignorable code points

    @Test
    func testIgnorableControlIsIdentifierPart() {
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x0001)))
    }

    @Test
    func testIgnorableFormatIsIdentifierPart() {
        #expect(boolValue(kk_char_isJavaIdentifierPart(0xFEFF)))
    }

    // MARK: - Other_ID_* characters

    @Test
    func testOtherIdCharactersAreNotIdentifierPart() {
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0x2118)))
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0x309B)))
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0x00B7)))
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0x0387)))
    }

    // MARK: - Surrogate code units

    @Test
    func testSurrogateIsNotIdentifierPart() {
        // Surrogate code units are not valid Java identifier parts.
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0xD800)))
        #expect(!boolValue(kk_char_isJavaIdentifierPart(0xDFFF)))
    }

    // MARK: - Letter number (Nl category)

    @Test
    func testLetterNumberIsIdentifierPart() {
        // U+2160 'Ⅰ' - Roman numeral one (letter number Nl)
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x2160)))
    }

    @Test
    func testEnclosingMarksAreNotJavaIdentifierParts() {
        // Unlike Mn and Mc, enclosing marks (Me) are excluded by Java.
        for code in [0x0488, 0x0489, 0x1ABE, 0x20DD, 0x20DE, 0x20DF, 0x20E0,
                     0x20E2, 0x20E3, 0x20E4, 0xA670, 0xA671, 0xA672] {
            #expect(!boolValue(kk_char_isJavaIdentifierPart(code)))
        }
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x0300))) // Mn
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x0903))) // Mc
    }

    // MARK: - Non-spacing combining marks (Mn category)

    @Test
    func testCombiningMarkIsIdentifierPart() {
        // U+0300 COMBINING GRAVE ACCENT (non-spacing mark Mn)
        #expect(boolValue(kk_char_isJavaIdentifierPart(0x0300)))
    }
}
#endif

// STDLIB-TEXT-PROP-010: Char.isJavaIdentifierStart runtime tests
// Tests that kk_char_isJavaIdentifierStart matches java.lang.Character.isJavaIdentifierStart semantics.

#if canImport(Testing)
@Suite
struct RuntimeCharIsJavaIdentifierStartTests {

    private func boolValue(_ raw: Int) -> Bool {
        kk_unbox_bool(raw) != 0
    }

    private func scalar(_ ch: Character) -> Int {
        Int(ch.unicodeScalars.first?.value ?? 0)
    }

    // MARK: - Letters (Lu / Ll / Lt / Lm / Lo)

    @Test
    func testUppercaseLetterIsIdentifierStart() {
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("A"))))
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("Z"))))
    }

    @Test
    func testLowercaseLetterIsIdentifierStart() {
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("a"))))
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("z"))))
    }

    @Test
    func testUnicodeLetterIsIdentifierStart() {
        // U+00E9 'é' - lowercase letter (Ll)
        #expect(boolValue(kk_char_isJavaIdentifierStart(0x00E9)))
        // U+4E2D '中' - CJK ideograph (other letter Lo)
        #expect(boolValue(kk_char_isJavaIdentifierStart(0x4E2D)))
    }

    // MARK: - Letter number (Nl category)

    @Test
    func testLetterNumberIsIdentifierStart() {
        // U+2160 'Ⅰ' - Roman numeral one (letter number Nl)
        #expect(boolValue(kk_char_isJavaIdentifierStart(0x2160)))
    }

    // MARK: - Currency symbol (Sc category)

    @Test
    func testDollarSignIsIdentifierStart() {
        // '$' is a currency symbol (Sc)
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("$"))))
    }

    // MARK: - Connector punctuation (Pc category)

    @Test
    func testUnderscoreIsIdentifierStart() {
        // '_' is connector punctuation (Pc)
        #expect(boolValue(kk_char_isJavaIdentifierStart(scalar("_"))))
    }

    // MARK: - Characters that are NOT identifier starts

    @Test
    func testDecimalDigitIsNotIdentifierStart() {
        // digits (Nd) are valid identifier parts, but NOT starts
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("0"))))
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("9"))))
    }

    @Test
    func testSpaceIsNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar(" "))))
    }

    @Test
    func testPlusIsNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("+"))))
    }

    @Test
    func testAtSignIsNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("@"))))
    }

    @Test
    func testPeriodIsNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("."))))
    }

    @Test
    func testExclamationIsNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(scalar("!"))))
    }

    // MARK: - Combining marks (Mn/Mc/Me) — valid identifier parts, but NOT starts

    @Test
    func testCombiningMarkIsNotIdentifierStart() {
        // U+0300 COMBINING GRAVE ACCENT (non-spacing mark Mn) — NOT a start char
        #expect(!boolValue(kk_char_isJavaIdentifierStart(0x0300)))
    }

    // MARK: - Other_ID_Start characters are not Java identifier starts

    @Test
    func testOtherIdStartCharactersAreNotIdentifierStart() {
        #expect(!boolValue(kk_char_isJavaIdentifierStart(0x2118)))
        #expect(!boolValue(kk_char_isJavaIdentifierStart(0x309B)))
    }

    // MARK: - Surrogate code units — NOT identifier starts (unlike isJavaIdentifierPart)

    @Test
    func testSurrogateIsNotIdentifierStart() {
        // Surrogates are valid identifier parts in Java, but not starts
        #expect(!boolValue(kk_char_isJavaIdentifierStart(0xD800)))
        #expect(!boolValue(kk_char_isJavaIdentifierStart(0xDFFF)))
    }
}
#endif

// STDLIB-TEXT-PROP-017: Char.isUnicodeIdentifierPart runtime tests
// Tests that kk_char_isUnicodeIdentifierPart matches Unicode identifier-part semantics.
// Unicode identifier part includes: letters (Lu/Ll/Lt/Lm/Lo), letter numbers (Nl),
// non-spacing marks (Mn), spacing marks (Mc), enclosing marks (Me),
// decimal digits (Nd), connector punctuation (Pc), format characters (Cf),
// identifier-ignorable control characters, and Unicode Other_ID_* characters.
// Unlike isJavaIdentifierPart, currency symbols (Sc) and surrogates are NOT included.

#if canImport(Testing)
@Suite
struct RuntimeCharIsUnicodeIdentifierPartTests {

    private func boolValue(_ raw: Int) -> Bool {
        kk_unbox_bool(raw) != 0
    }

    private func scalar(_ ch: Character) -> Int {
        Int(ch.unicodeScalars.first?.value ?? 0)
    }

    // MARK: - Letters (Lu, Ll, Lt, Lm, Lo)

    @Test
    func testAsciiLetterIsIdentifierPart() {
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(scalar("A"))))
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(scalar("z"))))
    }

    @Test
    func testUnicodeLetterIsIdentifierPart() {
        // U+00E9 'é' - lowercase letter (Ll)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x00E9)))
        // U+4E2D '中' - CJK ideograph (Lo)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x4E2D)))
    }

    // MARK: - Decimal digits (Nd)

    @Test
    func testDecimalDigitIsIdentifierPart() {
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(scalar("0"))))
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(scalar("9"))))
    }

    // MARK: - Letter numbers (Nl)

    @Test
    func testLetterNumberIsIdentifierPart() {
        // U+2160 'Ⅰ' - Roman numeral one (Nl)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x2160)))
    }

    // MARK: - Non-spacing combining marks (Mn)

    @Test
    func testNonspacingMarkIsIdentifierPart() {
        // U+0300 COMBINING GRAVE ACCENT (Mn)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x0300)))
    }

    // MARK: - Connector punctuation (Pc)

    @Test
    func testUnderscoreIsIdentifierPart() {
        // '_' U+005F is connector punctuation (Pc)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(scalar("_"))))
    }

    // MARK: - Format characters (Cf) - identifier-ignorable but valid part

    @Test
    func testFormatCharIsIdentifierPart() {
        // U+200C ZERO WIDTH NON-JOINER (Cf) - identifier-ignorable
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x200C)))
    }

    // MARK: - Other_ID_Start / Other_ID_Continue characters

    @Test
    func testOtherIdStartCharactersAreIdentifierPart() {
        // U+2118 SCRIPT CAPITAL P (Other_ID_Start)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x2118)))
        // U+309B KATAKANA-HIRAGANA VOICED SOUND MARK (Other_ID_Start)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x309B)))
    }

    @Test
    func testOtherIdContinueCharactersAreIdentifierPart() {
        // U+00B7 MIDDLE DOT (Other_ID_Continue)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x00B7)))
        // U+0387 GREEK ANO TELEIA (Other_ID_Continue)
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x0387)))
    }

    // MARK: - Ignorable control characters

    @Test
    func testIgnorableControlIsIdentifierPart() {
        #expect(boolValue(kk_char_isUnicodeIdentifierPart(0x0001)))
    }

    // MARK: - Characters NOT in isUnicodeIdentifierPart (differ from isJavaIdentifierPart)

    @Test
    func testDollarSignIsNotIdentifierPart() {
        // '$' U+0024 is currency symbol (Sc) - valid for Java but NOT Unicode
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(scalar("$"))))
    }

    @Test
    func testSurrogateIsNotIdentifierPart() {
        // Java treats surrogates as identifier parts, but Unicode standard does not
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(0xD800)))
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(0xDFFF)))
    }

    // MARK: - Characters that are NOT identifier parts at all

    @Test
    func testSpaceIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(scalar(" "))))
    }

    @Test
    func testPlusIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(scalar("+"))))
    }

    @Test
    func testAtSignIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(scalar("@"))))
    }

    @Test
    func testPeriodIsNotIdentifierPart() {
        #expect(!boolValue(kk_char_isUnicodeIdentifierPart(scalar("."))))
    }
}
#endif

#if canImport(Testing)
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

#if canImport(Testing)
import Testing
import RuntimeABI
@testable import Runtime

@Suite
struct RuntimeCharTests {
    // KSP-662: kotlin.text.CharConversions owns conversion logic; the runtime
    // retains only Unicode case-mapping and digitOf table lookup.

    @Test(arguments: ["__kk_char_uppercase_code", "__kk_char_lowercase_code", "__kk_char_titlecase_code"])
    func scalarCaseCodeABIIsNonthrowing(name: String) throws {
        let spec = try #require(RuntimeABISpec.byName[name])
        #expect(!spec.isThrowing)
        #expect(spec.parameters == [RuntimeABIParameter(name: "code", type: .intptr)])
        #expect(spec.returnType == .intptr)
        #expect(!spec.returnsRawBoolean)
    }

    @Test func charCaseConversionPreservesUnicodeMappings() {
        #expect(runtimeTestStringValue(__kk_char_uppercase_string(scalarValue(of: "ß"))) == "SS")
        #expect(runtimeTestStringValue(__kk_char_titlecase_string(scalarValue(of: "ǆ"))) == "ǅ")
        #expect(runtimeTestStringValue(__kk_char_lowercase_string(scalarValue(of: "İ"))) == "i\u{0307}")
    }

    @Test func lowercaseCodeUsesOnlySingleScalarLowercaseMappings() {
        // U+0130 fully lowercases to "i" + U+0307, but its simple mapping is "i".
        #expect(__kk_char_lowercase_code(scalarValue(of: "İ")) == scalarValue(of: "i"))
        #expect(__kk_char_lowercase_code(scalarValue(of: "A")) == scalarValue(of: "a"))
        #expect(__kk_char_lowercase_code(scalarValue(of: "5")) == scalarValue(of: "5"))
    }

    @Test func uppercaseCodeUsesOneToOneUppercaseMapping() {
        #expect(__kk_char_uppercase_code(scalarValue(of: "a")) == scalarValue(of: "A"))
        #expect(__kk_char_uppercase_code(scalarValue(of: "ω")) == scalarValue(of: "Ω"))
        // 'ß' maps to the multi-scalar "SS"; the caller keeps the original Char.
        #expect(__kk_char_uppercase_code(scalarValue(of: "ß")) == -1)
        #expect(__kk_char_uppercase_code(scalarValue(of: "1")) == scalarValue(of: "1"))
    }

    @Test func titlecaseCodeUsesOneToOneTitlecaseMapping() {
        #expect(__kk_char_titlecase_code(scalarValue(of: "a")) == scalarValue(of: "A"))
        #expect(__kk_char_titlecase_code(scalarValue(of: "ǆ")) == scalarValue(of: "ǅ"))
        #expect(__kk_char_titlecase_code(scalarValue(of: "+")) == scalarValue(of: "+"))
    }

    @Test func uppercaseCodeUsesSimpleMappingForIotaSubscriptLetters() {
        // Full mapping is "ἈΙ"; the simple mapping is the titlecase letter U+1F88.
        #expect(__kk_char_uppercase_code(0x1F80) == 0x1F88)
    }

    @Test func caseStringBridgesKeepLoneSurrogates() {
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_uppercase_string(0xD83D))) == [0xD83D])
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_lowercase_string(0xDE00))) == [0xDE00])
        #expect(runtimeKotlinStringUTF16CodeUnits(runtimeTestStringValue(__kk_char_titlecase_string(0xD83D))) == [0xD83D])
    }

    @Test func caseMappingBridgesRejectUnpairedSurrogates() {
        #expect(__kk_char_uppercase_code(0xD800) == -1)
        #expect(__kk_char_lowercase_code(0xD800) == -1)
        #expect(__kk_char_titlecase_code(0xD800) == -1)
    }

    @Test func categoryReadersAgreeForEveryUTF16CodeUnit() {
        let mismatches = (0 ... 0xFFFF).filter {
            kk_char_category($0) != __kk_char_unicode_category($0)
        }
        #expect(mismatches.count == 0)
        #expect((0xD800 ... 0xDFFF).allSatisfy { kk_char_category($0) == 18 })
    }

    @Test func categoryReadersKeepTheirInvalidRawFallbacks() {
        for code in [-1, 0x110000] {
            #expect(kk_char_category(code) == -1)
            #expect(__kk_char_unicode_category(code) == 0)
        }
        #expect(kk_char_category(0x10000) == __kk_char_unicode_category(0x10000))
    }

    @Test func nullableDoubleDigitConversionReturnsValueOrNullSentinel() throws {
        for (code, expected) in [(0x30, 0.0), (0x39, 9.0), (0x0665, 5.0), (0xFF14, 4.0)] {
            let raw = kk_char_toDoubleOrNull(code)
            try #require(raw != runtimeNullSentinelInt)
            #expect(kk_unbox_double_nonnull(raw) == kk_double_to_bits(expected))
        }
        for code in [0x2B, 0x41, 0x00BD, 0xD800] {
            #expect(kk_char_toDoubleOrNull(code) == runtimeNullSentinelInt)
        }
    }

    // MARK: - KSP-662: __kk_char_digit_value (equivalent to kotlin.text.digitOf)

    @Test func digitValue_asciiDigitsAndLatinLetters() {
        #expect(__kk_char_digit_value(scalarValue(of: "5")) == 5)
        #expect(__kk_char_digit_value(scalarValue(of: "0")) == 0)
        #expect(__kk_char_digit_value(scalarValue(of: "a")) == 10)
        #expect(__kk_char_digit_value(scalarValue(of: "F")) == 15)
        #expect(__kk_char_digit_value(scalarValue(of: "z")) == 35)
    }

    @Test func digitValue_rejectsNonDigitAscii() {
        #expect(__kk_char_digit_value(scalarValue(of: "+")) == -1)
        #expect(__kk_char_digit_value(scalarValue(of: " ")) == -1)
    }

    /// Kotlin accepts Unicode decimal digits (category Nd).
    /// e.g. Arabic-Indic '٥' (U+0665) and fullwidth '５' (U+FF15) both equal 5.
    @Test func digitValue_acceptsUnicodeDecimalDigits() {
        #expect(__kk_char_digit_value(0x0665) == 5) // Arabic-Indic five
        #expect(__kk_char_digit_value(0x0669) == 9) // Arabic-Indic nine
        #expect(__kk_char_digit_value(0xFF15) == 5) // fullwidth digit five
        #expect(__kk_char_digit_value(0x0969) == 3) // Devanagari digit three
        #expect(__kk_char_digit_value(0x0967) == 1) // Devanagari digit one
    }

    /// Kotlin accepts fullwidth Latin letters as digits >= 10.
    @Test func digitValue_acceptsFullwidthLatinLetters() {
        #expect(__kk_char_digit_value(0xFF21) == 10) // fullwidth 'A'
        #expect(__kk_char_digit_value(0xFF41) == 10) // fullwidth 'a'
        #expect(__kk_char_digit_value(0xFF3A) == 35) // fullwidth 'Z'
    }

    /// Non-Latin letters are never valid digits > 9 (doc note: only Latin letters).
    @Test func digitValue_rejectsNonLatinLetter() {
        #expect(__kk_char_digit_value(0x03B2) == -1) // Greek small beta 'β'
    }

    private func scalarValue(of character: Character) -> Int {
        Int(character.unicodeScalars.first?.value ?? 0)
    }
}
#endif

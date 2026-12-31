#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeLocaleLanguageTagTests {
    @Test
    func countryOnlyLocaleLanguageTagsUseUndAndValidASCIIRegions() {
        let cases: [(String, String, String)] = [
            ("", "", "und"), ("us", "US", "und-US"), ("419", "419", "und-419"),
            ("JPN", "JPN", "und"), ("A1", "A1", "und"), ("日本", "日本", "und"),
            ("ß", "ß", "und"), ("Åé", "Åé", "und"),
        ]
        for (source, country, tag) in cases {
            let raw = RuntimeTests.makeLocale(language: "", country: source)
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_language(raw))?.value == "")
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_country(raw))?.value == country)
            #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(raw))?.value == tag)
        }
        let rootTag = __kk_locale_for_language_tag(runtimeMakeStringRaw(""))
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(rootTag))?.value == "und")
        let control = RuntimeTests.makeLocale(language: "ja", country: "jp")
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(control))?.value == "ja-JP")
    }
}

@Suite
struct RuntimeStringLocaleTests {
    private func boolValue(_ raw: Int) -> Bool {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw),
              let box = tryCast(ptr, to: RuntimeBoolBox.self)
        else {
            return false
        }
        return box.value
    }

    private func flatLocaleStringValue(
        _ value: String,
        locale: Int,
        using call: (
            UnsafePointer<UInt8>?,
            Int,
            Int,
            Int,
            Int,
            UnsafeMutablePointer<Int>?,
            UnsafeMutablePointer<Int>?,
            UnsafeMutablePointer<Int>?
        ) -> UnsafeMutablePointer<UInt8>?
    ) -> String {
        withRuntimeTestRegisteredFlatString(value) { data, length, byteCount, hash in
            var outLength = 0
            var outByteCount = 0
            var outHash = 0
            let outData = call(data, length, byteCount, hash, locale, &outLength, &outByteCount, &outHash)
            return runtimeStringFromFlatFields(
                data: outData.map { UnsafePointer($0) },
                length: outLength,
                byteCount: outByteCount,
                hash: outHash
            )
        }
    }

    private func makeLocale(_ identifier: String) -> Int {
        withRuntimeTestRegisteredFlatString(identifier) { data, length, byteCount, hash in
            __kk_locale_new_flat(data, length, byteCount, hash)
        }
    }

    @Test
    func localeConstructorsRegisterNominalTypeIdentity() {
        let localeTypeID = runtimeStableNominalTypeID(fqName: "java.util.Locale")
        let localeToken = nominalTypeToken(for: "java.util.Locale")
        let nullableToken = localeToken | Int(RuntimeTypeTokenEncoding.nullableBit)
        let locales = [makeLocale("tr"), RuntimeTests.makeLocale(language: "en", country: "US")]
        for locale in locales {
            #expect(runtimeObjectTypeID(rawValue: locale) == localeTypeID)
            #expect(kk_op_is(locale, localeToken) == 1)
            #expect(kk_op_is(locale, nullableToken) == 1)
            #expect(kk_op_safe_cast(locale, localeToken) == locale)
            #expect(kk_op_is(locale, nominalTypeToken(for: "java.text.DateFormat")) == 0)
            #expect(kk_op_is(locale, Int(RuntimeTypeTokenEncoding.stringBase)) == 0)
        }
        #expect(kk_op_is(runtimeNullSentinelInt, localeToken) == 0)
        #expect(kk_op_is(runtimeNullSentinelInt, nullableToken) == 1)
        #expect(kk_op_is(runtimeMakeStringRaw("en_US"), localeToken) == 0)
    }

    @Test(arguments: [false, true], [false, true])
    func defaultAndNullLocaleFormatShareFlatABI(useList: Bool, fails: Bool) {
        let value = kk_box_int(7)
        let args = useList ? registerRuntimeObject(RuntimeListBox(elements: [value])) : runtimeMakeArrayRaw([value])
        let root = RuntimeGCRootedValue(args)
        defer { withExtendedLifetime(root) {} }
        let template = fails ? "%q" : "é\u{0}%05d"
        withRuntimeTestRegisteredFlatString(template) { data, length, byteCount, hash in
            for explicitNull in [false, true] {
                var outLength = 99, outByteCount = 99, outHash = 99, thrown = 99
                let result: UnsafeMutablePointer<UInt8>?
                if explicitNull {
                    result = __kk_string_format_locale_flat(runtimeNullSentinelInt, data, length, byteCount, hash, args,
                        &outLength, &outByteCount, &outHash, &thrown)
                } else {
                    result = __kk_string_format_flat(data, length, byteCount, hash, args,
                        &outLength, &outByteCount, &outHash, &thrown)
                }
                if fails {
                    #expect(result == nil && outLength == 0 && outByteCount == 0 && outHash == 0)
                    #expect(runtimeThrowableBox(from: thrown)?.exceptionFQName == "java.util.UnknownFormatConversionException")
                    #expect(runtimeThrowableBox(from: thrown)?.message == "Conversion = 'q'")
                } else {
                    let expected = "é\u{0}00007"
                    #expect(thrown == 0 && result != nil)
                    #expect(runtimeStringFromFlatFields(data: result.map { UnsafePointer($0) },
                        length: outLength, byteCount: outByteCount, hash: outHash) == expected)
                    #expect(outLength == expected.utf16.count && outByteCount == expected.utf8.count && outHash == 0)
                }
                let withoutThrown = explicitNull ? __kk_string_format_locale_flat(runtimeNullSentinelInt, data, length, byteCount, hash, args, nil, nil, nil, nil)
                    : __kk_string_format_flat(data, length, byteCount, hash, args, nil, nil, nil, nil)
                #expect((withoutThrown == nil) == fails)
            }
        }
    }

    @Test
    func testLocaleLowercaseUsesTurkishRules() {
        let result = flatLocaleStringValue(
            "I",
            locale: makeLocale("tr"),
            using: __kk_lowercase_locale_flat
        )
        #expect(result == "ı")
    }

    @Test
    func testLocaleUppercaseUsesTurkishRules() {
        let result = flatLocaleStringValue(
            "i",
            locale: makeLocale("tr"),
            using: __kk_uppercase_locale_flat
        )
        #expect(result == "İ")
    }

    @Test
    func caseConversionPreservesUTF16Boundaries() {
        let cases: [(input: [UInt16], lower: [UInt16], upper: [UInt16])] = [
            ([], [], []),
            ([0], [0], [0]),
            ([0, 65, 98, 0], [0, 97, 98, 0], [0, 65, 66, 0]),
            ([65, 0, 0, 98], [97, 0, 0, 98], [65, 0, 0, 66]),
            ([65, 0xD83D, 98], [97, 0xD83D, 98], [65, 0xD83D, 66]),
            ([0xDC00, 65, 0xD800], [0xDC00, 97, 0xD800], [0xDC00, 65, 0xD800]),
            ([0xD800, 0, 0xDC00], [0xD800, 0, 0xDC00], [0xD800, 0, 0xDC00]),
            ([0xE800, 0xE000, 65], [0xE800, 0xE000, 97], [0xE800, 0xE000, 65]),
            ([0xDF, 0, 0x130], [0xDF, 0, 105, 0x307], [83, 83, 0, 0x130]),
            ([0x39F, 0x3A3, 0, 0x39F, 0x3A3], [0x3BF, 0x3C2, 0, 0x3BF, 0x3C2], [0x39F, 0x3A3, 0, 0x39F, 0x3A3]),
            ([0x39F, 0x3A3, 0xD800, 0x39F, 0x3A3], [0x3BF, 0x3C2, 0xD800, 0x3BF, 0x3C2], [0x39F, 0x3A3, 0xD800, 0x39F, 0x3A3]),
            ([65, 0x3A3, 0, 66], [97, 0x3C2, 0, 98], [65, 0x3A3, 0, 66]),
            ([65, 0, 0x3A3], [97, 0, 0x3C3], [65, 0, 0x3A3]),
            ([65, 0x3A3, 0xD800, 66], [97, 0x3C2, 0xD800, 98], [65, 0x3A3, 0xD800, 66]),
            ([65, 0xD800, 0x3A3], [97, 0xD800, 0x3C3], [65, 0xD800, 0x3A3]),
            // Deseret uppercase and lowercase letters form valid surrogate pairs.
            ([0xD801, 0xDC00, 0, 0xD801, 0xDC28], [0xD801, 0xDC28, 0, 0xD801, 0xDC28], [0xD801, 0xDC00, 0, 0xD801, 0xDC00]),
        ]
        let us = RuntimeTests.makeLocale(language: "en", country: "US")
        for testCase in cases {
            let source = runtimeKotlinStringFromUTF16CodeUnits(testCase.input)
            let raw = runtimeMakeStringRaw(source)
            #expect(runtimeStringUTF16CodeUnits(kk_string_lowercase(raw)) == testCase.lower)
            #expect(runtimeStringUTF16CodeUnits(kk_string_uppercase(raw)) == testCase.upper)
            for locale in [us, 0] {
                #expect(runtimeStringUTF16CodeUnits(__kk_lowercase_locale(raw, locale)) == testCase.lower)
                #expect(runtimeStringUTF16CodeUnits(__kk_uppercase_locale(raw, locale)) == testCase.upper)
                #expect(runtimeKotlinStringUTF16CodeUnits(flatLocaleStringValue(source, locale: locale, using: __kk_lowercase_locale_flat)) == testCase.lower)
                #expect(runtimeKotlinStringUTF16CodeUnits(flatLocaleStringValue(source, locale: locale, using: __kk_uppercase_locale_flat)) == testCase.upper)
            }
            let lowerFlat = flatLocaleStringValue(source, locale: 0) { data, length, byteCount, hash, _, outLength, outByteCount, outHash in
                kk_string_lowercase_flat(data, length, byteCount, hash, outLength, outByteCount, outHash)
            }
            let upperFlat = flatLocaleStringValue(source, locale: 0) { data, length, byteCount, hash, _, outLength, outByteCount, outHash in
                kk_string_uppercase_flat(data, length, byteCount, hash, outLength, outByteCount, outHash)
            }
            #expect(runtimeKotlinStringUTF16CodeUnits(lowerFlat) == testCase.lower)
            #expect(runtimeKotlinStringUTF16CodeUnits(upperFlat) == testCase.upper)
        }
    }

    @Test
    func localeCaseMappingKeepsContextWithinRuns() {
        let turkish = makeLocale("tr")
        let source = runtimeKotlinStringFromUTF16CodeUnits([0x49, 0x307, 0, 0xD800, 0x49, 0x307])
        let lower = flatLocaleStringValue(source, locale: turkish, using: __kk_lowercase_locale_flat)
        #expect(runtimeKotlinStringUTF16CodeUnits(lower) == [105, 0, 0xD800, 105])
        let upperSource = runtimeKotlinStringFromUTF16CodeUnits([105, 0, 0xDC00, 105])
        let upper = flatLocaleStringValue(upperSource, locale: turkish, using: __kk_uppercase_locale_flat)
        #expect(runtimeKotlinStringUTF16CodeUnits(upper) == [0x130, 0, 0xDC00, 0x130])
        let lithuanian = makeLocale("lt")
        let accented = runtimeKotlinStringFromUTF16CodeUnits([0x49, 0x301, 0, 0x49, 0x301])
        let accentedLower = flatLocaleStringValue(accented, locale: lithuanian, using: __kk_lowercase_locale_flat)
        #expect(runtimeKotlinStringUTF16CodeUnits(accentedLower) == [105, 0x307, 0x301, 0, 105, 0x307, 0x301])
    }

    @Test
    func testLocaleCompareToFlatMatchesBasicOrdering() {
        let locale = makeLocale("en_US")
        withRuntimeTestRegisteredFlatString("abc") { lhsData, lhsLength, lhsByteCount, lhsHash in
            withRuntimeTestRegisteredFlatString("abd") { rhsData, rhsLength, rhsByteCount, rhsHash in
                let result = __kk_string_compareTo_locale_flat(
                    lhsData,
                    lhsLength,
                    lhsByteCount,
                    lhsHash,
                    rhsData,
                    rhsLength,
                    rhsByteCount,
                    rhsHash,
                    locale
                )
                #expect(result == -1)
            }
        }
    }

    @Test
    func testLocaleEqualityAndHashCodeAreValueBased() {
        let lhs = RuntimeTests.makeLocale(language: "en", country: "US")
        let rhs = RuntimeTests.makeLocale(language: "en", country: "US")

        #expect(boolValue(kk_any_equals(lhs, 0, rhs, 0)))
        #expect(kk_any_hashCode(lhs, 0) == kk_any_hashCode(rhs, 0))
    }

    @Test(arguments: [
        ("en", "US", "en_US"),
        ("tr", "TR", "tr_TR"),
        ("EN", "us", "en_US"),
        ("en", "", "en"),
        ("", "us", "_US"),
        ("", "", ""),
        ("en_US", "gb", "en_us_GB"),
    ])
    func testLocaleToString(language: String, country: String, expected: String) {
        let locale = RuntimeTests.makeLocale(language: language, country: country)
        var length = 0
        var byteCount = 0
        var hash = 0
        let data = __kk_locale_toString_flat(locale, &length, &byteCount, &hash)
        #expect(runtimeStringFromFlatFields(
            data: data.map { UnsafePointer($0) }, length: length, byteCount: byteCount, hash: hash
        ) == expected)
        #expect(length == expected.utf16.count)
        #expect(byteCount == expected.utf8.count)
        // Runtime-produced flat strings leave the cached hash unset.
        #expect(hash == 0)
        #expect(runtimeRenderAnyForPrint(locale) == expected)
        #expect(runtimeElementToString(locale) == expected)
    }

    @Test
    func localeRawGettersAndFlatArgumentDefaultsPreserveValues() {
        let us = RuntimeTests.makeLocale(language: "EN", country: "us")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_language(us))?.value == "en")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_country(us))?.value == "US")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_variant(us))?.value == "")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_display_language(us, us))?.value == "English")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_display_country(us, us))?.value == "United States")
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_display_name(us, us))?.value == "English (United States)")
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(us))?.value == "en-US")
        let countryOnly = RuntimeTests.makeLocale(language: "", country: "us")
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(countryOnly))?.value == "und-US")
        let mixed = makeLocale("en_US")
        #expect(runtimeStringBox(fromRaw: __kk_locale_to_language_tag(mixed))?.value == "en-US")
        let empty = __kk_locale_new_flat(nil, 5, 6, 7)
        #expect(runtimeStringBox(fromRaw: __kk_locale_get_language(empty))?.value == "")
        let ownedBytes: [UInt8] = [65]
        ownedBytes.withUnsafeBufferPointer { bytes in
            let locale = __kk_locale_new_language_country_flat(bytes.baseAddress, 1, -1, 99, nil, 0, 0, 0)
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_language(locale))?.value == "")
            #expect(runtimeStringBox(fromRaw: __kk_locale_get_country(locale))?.value == "")
        }
    }

    @Test(arguments: [("EN", "en"), ("en_US", "en_us"), ("", "")])
    func testLanguageOnlyLocaleToString(language: String, expected: String) {
        #expect(runtimeElementToString(makeLocale(language)) == expected)
    }
}
#endif

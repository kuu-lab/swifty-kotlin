@testable import Runtime
import Testing

/// KUU-4590: isolated UTF-16 surrogates cannot be stored in a Swift string
/// (every NSString/String path repairs them to U+FFFD), so the regex runtime
/// encodes the ICU-domain subject and pattern with escape pairs. These tests
/// exercise the kk_regex public API over inputs containing isolated
/// surrogates and private-use scalars.
@Suite(.runtimeIsolation(.all))
struct RuntimeRegexSurrogateMarkerTests {
    private func kotlinString(_ units: [UInt16]) -> String {
        runtimeKotlinStringFromUTF16CodeUnits(units)
    }

    private func makeRegex(_ pattern: String) -> Int {
        withRuntimeTestScopedFlatString(pattern) { data, length, byteCount, hash in
            kk_regex_create_flat(data, length, byteCount, hash, nil)
        }
    }

    private func findAllValues(_ regexRaw: Int, units: [UInt16]) -> [String] {
        let matchesRaw = withRuntimeTestScopedFlatString(kotlinString(units)) { data, length, byteCount, hash in
            kk_regex_findAll_flat(regexRaw, data, length, byteCount, hash)
        }
        guard let ptr = UnsafeMutableRawPointer(bitPattern: matchesRaw),
              let box = tryCast(ptr, to: RuntimeListBox.self) else { return [] }
        return box.elements.map { runtimeString(__kk_match_result_group_value($0, 0)) }
    }

    private func findFirst(_ regexRaw: Int, units: [UInt16], startIndex: Int = 0) -> Int {
        withRuntimeTestScopedFlatString(kotlinString(units)) { data, length, byteCount, hash in
            kk_regex_find_flat(regexRaw, data, length, byteCount, hash, startIndex)
        }
    }

    @Test(arguments: [UInt16(0xDC00), 0xDE00, 0xDFFF])
    func lowSurrogateCanStartAMatchInsideAPair(_ low: UInt16) {
        let regex = makeRegex(kotlinString([low]))
        let units: [UInt16] = [0x78, 0xD83D, low, 0x79]
        for offset in [0, 1, 3, 4] {
            #expect(findFirst(regex, units: units, startIndex: offset) == runtimeNullSentinelInt)
        }
        let match = findFirst(regex, units: units, startIndex: 2)
        #expect(match != runtimeNullSentinelInt)
        #expect(__kk_match_result_group_start(match, 0) == 2)
        #expect(__kk_match_result_group_end(match, 0) == 2)
        #expect(runtimeStringUTF16CodeUnits(__kk_match_result_group_value(match, 0)) == [low])
        #expect(__kk_match_result_next(match) == runtimeNullSentinelInt)
    }

    @Test
    func lowSurrogateSearchKeepsCapturesAndLaterPairsIntact() {
        let units: [UInt16] = [0xE800, 0xD83D, 0xDE00, 0x79, 0xD83D, 0xDE00, 0x7A, 0xDE00]
        let low = kotlinString([0xDE00])
        for pattern in [low, "\\uDE00", "\\x{DE00}"] {
            let regex = makeRegex("(" + pattern + ")")
            let first = findFirst(regex, units: units, startIndex: 2)
            let next = __kk_match_result_next(first)
            for (match, offset) in [(first, 2), (next, 7)] {
                #expect(match != runtimeNullSentinelInt)
                #expect(__kk_match_result_group_count(match) == 2)
                #expect(__kk_match_result_group_start(match, 1) == offset)
                #expect(__kk_match_result_group_end(match, 1) == offset)
                #expect(runtimeStringUTF16CodeUnits(__kk_match_result_group_value(match, 1)) == [0xDE00])
            }
            #expect(__kk_match_result_next(next) == runtimeNullSentinelInt)
        }
        let afterPair = findFirst(makeRegex("(?<=\u{1F600})y"), units: units, startIndex: 2)
        #expect(__kk_match_result_group_start(afterPair, 0) == 3)
        #expect(findFirst(makeRegex("^" + low), units: units, startIndex: 2) == runtimeNullSentinelInt)
        #expect(findFirst(makeRegex(low), units: [0xE800, 0xE600]) == runtimeNullSentinelInt)
    }

    @Test
    func lowSurrogateAlternativesStayGrouped() {
        let low = kotlinString([0xDE00])
        let units: [UInt16] = [0xD83D, 0xDE00, 0xDE00, 0x79]
        for pattern in [low + "+", "\\uDE00+", "[" + low + "]+", "[\\uDE00]+"] {
            let regex = makeRegex(pattern)
            let match = findFirst(regex, units: units, startIndex: 1)
            #expect(__kk_match_result_group_start(match, 0) == 1)
            #expect(__kk_match_result_group_end(match, 0) == 2)
            #expect(__kk_match_result_group_start(findFirst(regex, units: units), 0) == 2)
        }
        let privateUnits: [UInt16] = [0xE800, 0xE600]
        let literal = makeRegex(kotlinString(privateUnits))
        #expect(findFirst(literal, units: units, startIndex: 1) == runtimeNullSentinelInt)
        #expect(__kk_match_result_group_end(findFirst(literal, units: privateUnits), 0) == 1)
    }

    @Test
    func propertyShorthandAndBracesUseTheSameEmission() {
        let units: [UInt16] = [0x41, 0x31, 0x20, 0x21, 0xD800, 0xE005]
        for mode in ["", "(?U)"] {
            for escape in ["p", "P"] {
                for letter in ["L", "M", "N", "P", "S", "Z", "C"] {
                    let short = "\\\(escape)\(letter)"
                    let braced = "\\\(escape){\(letter)}"
                    for inClass in [false, true] {
                        let a = mode + (inClass ? "[\(short)]" : short)
                        let b = mode + (inClass ? "[\(braced)]" : braced)
                        #expect(translateJavaPatternForICU(a) == translateJavaPatternForICU(b))
                        let shortRegex = makeRegex(a)
                        let bracedRegex = makeRegex(b)
                        #expect(shortRegex != 0 && shortRegex != runtimeNullSentinelInt)
                        #expect(bracedRegex != 0 && bracedRegex != runtimeNullSentinelInt)
                        #expect(findAllValues(shortRegex, units: units) == findAllValues(bracedRegex, units: units))
                    }
                }
            }
        }
        for fragment in ["\\p", "\\P", "\\p{", "\\P{", "\\p{L", "\\P{L", "\\pX", "\\PX"] {
            #expect(translateJavaPatternForICU(fragment) == fragment)
        }
    }

    @Test
    func subjectICURoundTripPreservesUnitsAndBoundaryMappings() {
        let cases: [[UInt16]] = [
            [], [0x41, 0, 0x42], [0xD800], [0xDC00],
            [0xD83D, 0xDE00], [0xE000, 0xE800, 0xE801, 0xE802],
            [0x41, 0xD800, 0xE005, 0x42, 0xDC00, 0],
        ]
        for units in cases {
            let original = RegexSubject(units: units)
            let decoded = RegexSubject(icuSubject: original.icu)
            #expect(decoded.units == units)
            #expect(decoded.icu == original.icu)
            #expect(decoded.icuUnits == original.icuUnits)
            #expect(decoded.icuToUnit == original.icuToUnit)
            #expect(decoded.unitToIcu == original.unitToIcu)
        }
    }

    @Test
    func surrogateCategoryMatchesIsolatedSurrogates() {
        let regex = makeRegex("\\p{Cs}")
        // "xa\uD800b\uDC00" — two isolated surrogates, index 2 and 4.
        let values = findAllValues(regex, units: [0x78, 0x61, 0xD800, 0x62, 0xDC00])
        #expect(values.count == 2)
        let regexNever = makeRegex("\\p{Cs}")
        // private-use scalars are not surrogates
        #expect(findAllValues(regexNever, units: [0x41, 0xE005, 0x42]).isEmpty)
    }

    @Test
    func surrogateClassRangeMatchesPairSequence() {
        let regex = makeRegex("[\\uD800-\\uDFFF]")
        let values = findAllValues(regex, units: [0x61, 0xD800, 0x62])
        #expect(values.count == 1)
    }

    @Test
    func otherCategoryCIncludesSurrogates() {
        let regex = makeRegex("\\p{C}")
        #expect(findAllValues(regex, units: [0xD800]).count == 1)
        #expect(findAllValues(regex, units: [0x61]).isEmpty)
    }


    @Test
    func surrogateBlocksMatchTheirHalves() {
        let high = makeRegex("\\p{InHigh Surrogates}")
        #expect(findAllValues(high, units: [0xD800, 0xDBFF]).count == 2)
        #expect(findAllValues(high, units: [0xDC00]).isEmpty)
        let low = makeRegex("\\p{InLow Surrogates}")
        #expect(findAllValues(low, units: [0xDC00, 0xDFFF]).count == 2)
        #expect(findAllValues(low, units: [0xD800]).isEmpty)
    }

    @Test
    func dotMatchesWholeSurrogateUnit() {
        let regex = makeRegex("a.b")
        // dot must consume exactly one source unit — the surrogate pair in
        // the encoded domain — so "a\uD800b" matches as a whole.
        let values = findAllValues(regex, units: [0x61, 0xD800, 0x62])
        #expect(values.count == 1)
        // A valid surrogate pair is one code point: `.` still matches it.
        #expect(findAllValues(regex, units: [0x61, 0xD800, 0xDC00, 0x62]).count == 1)
    }

    @Test
    func translationsAreMarkerAware() {
        #expect(translateJavaPatternForICU("\\p{InHigh Surrogates}") == "\\uE800[\\uE000-\\uE3FF]")
        #expect(translateJavaPatternForICU("\\p{Cs}") == "\\uE800[\\uE000-\\uE7FF]")
        #expect(translateJavaPatternForICU("[\\uD800-\\uDFFF]") == "(?:[\\uD800-\\uDFFF]|\\uE800[\\uE000-\\uE7FF])")
        #expect(translateJavaPatternForICU("\\p{C}") == "(?:[\\p{C}--[\\uE000-\\uE801]]|\\uE800[\\uE000-\\uE7FF]|\\uE801[\\uE000-\\uE801])")
    }

    @Test
    func groupRangesReportKotlinUTF16Offsets() {
        let regex = makeRegex("x(\\p{Cs})")
        let match = findFirst(regex, units: [0x78, 0xD800])
        #expect(match != runtimeNullSentinelInt)
        // group 1 = the surrogate at unit index 1..1.
        let start = __kk_match_result_group_start(match, 1)
        let end = __kk_match_result_group_end(match, 1)
        #expect(start == 1)
        #expect(end == 1)
    }

    @Test
    func matchRangesReuseUTF16MappingForMissingAndEmptyGroups() {
        let regex = makeRegex("(\\p{Cs})(x)?()")
        let units: [UInt16] = [0xD800, 0x71, 0xDC00]
        let first = findFirst(regex, units: units)
        let second = __kk_match_result_next(first)
        for (match, offset, unit) in [(first, 0, units[0]), (second, 2, units[2])] {
            #expect(match != runtimeNullSentinelInt)
            #expect(__kk_match_result_group_count(match) == 4)
            for group in [0, 1] {
                let value = __kk_match_result_group_value(match, group)
                #expect(runtimeStringUTF16CodeUnits(value) == [unit])
                #expect(__kk_match_result_group_start(match, group) == offset)
                #expect(__kk_match_result_group_end(match, group) == offset)
            }
            #expect(__kk_match_result_group_start(match, 2) == -1)
            #expect(__kk_match_result_group_end(match, 2) == -1)
            #expect(__kk_match_result_group_start(match, 3) == offset + 1)
            #expect(__kk_match_result_group_end(match, 3) == offset)
            #expect(runtimeStringUTF16CodeUnits(__kk_match_result_group_value(match, 3)).isEmpty)
        }
        #expect(__kk_match_result_next(second) == runtimeNullSentinelInt)
    }

    @Test
    func negatedCsDoesNotMatchPrivatePairs() {
        let regex = makeRegex("\\P{Cs}")
        // private-use scalar \uE005: \P{Cs} must match it — and must match
        // its pair encoding as one unit, not two markers.
        #expect(findAllValues(regex, units: [0x61, 0xE005]).count == 2)
        #expect(findAllValues(regex, units: [0xD800]).isEmpty)
    }

    @Test
    func matchEntireAndReplaceWork() {
        let entire = makeRegex("x\\p{Cs}y")
        let matched = withRuntimeTestScopedFlatString(kotlinString([0x78, 0xD800, 0x79])) { data, length, byteCount, hash in
            kk_regex_matchEntire_flat(entire, data, length, byteCount, hash)
        }
        #expect(matched != runtimeNullSentinelInt)

        let replaceRegex = makeRegex("\\p{Cs}")
        let subjectRaw = runtimeMakeStringRaw(kotlinString([0x61, 0xD800, 0x62]))
        let templateRaw = runtimeMakeStringRaw("Z")
        var thrown = 0
        let replaced = kk_string_replace_regex(subjectRaw, replaceRegex, templateRaw, &thrown)
        #expect(thrown == 0)
        #expect(runtimeString(replaced) == "aZb")
    }

    @Test
    func negatedShorthandMatchesSurrogateOnce() {
        // \D must match an isolated surrogate as ONE unit (JVM), not as two
        // marker scalars — otherwise replace produces "XX" per unit.
        let regex = makeRegex("\\D")
        let values = findAllValues(regex, units: [0x61, 0xD800, 0x62])
        #expect(values.count == 3)
        let unicodeRegex = makeRegex("(?U)\\D")
        #expect(findAllValues(unicodeRegex, units: [0x61, 0xD800, 0x62]).count == 3)
        // `\P{L}` (non-letter) skips the letters and matches the surrogate once.
        let propRegex = makeRegex("\\P{L}")
        #expect(findAllValues(propRegex, units: [0x61, 0xD800, 0x62]).count == 1)
        // `\p{L}` (letter) does not match the surrogate at all.
        let letterRegex = makeRegex("\\p{L}")
        #expect(findAllValues(letterRegex, units: [0x61, 0xD800, 0x62]).count == 2)
        // A negated class inside `[...]` keeps the surrogate match too.
        let classRegex = makeRegex("[\\D]")
        #expect(findAllValues(classRegex, units: [0x61, 0xD800, 0x62]).count == 3)
        // `\p{Cs}` inside a class still covers the surrogate.
        let csClass = makeRegex("[x\\p{Cs}]")
        #expect(findAllValues(csClass, units: [0x61, 0xD800, 0x62]).count == 1)
        // \P{Cs} inside a class covers everything but the surrogate.
        let notCsClass = makeRegex("[\\P{Cs}]")
        #expect(findAllValues(notCsClass, units: [0x61, 0xD800, 0x62]).count == 2)
    }

    @Test
    func dotRespectsInlineFlags() {
        let plain = makeRegex(".")
        #expect(findAllValues(plain, units: [0x0A, 0x0D]).isEmpty)
        #expect(findAllValues(plain, units: [0x61]).count == 1)
        // (?s) DOT_MATCHES_ALL: `.` includes \n.
        let dotAll = makeRegex("(?s).")
        #expect(findAllValues(dotAll, units: [0x0A]).count == 1)
        #expect(findAllValues(dotAll, units: [0xD800]).count == 1)
        // (?d) UNIX_LINES: `.` excludes only \n, so \r matches.
        let unix = makeRegex("(?d).")
        #expect(findAllValues(unix, units: [0x0D]).count == 1)
        #expect(findAllValues(unix, units: [0x0A]).isEmpty)
        // Scoped flag group: (?s:.) inside does not leak to the outside.
        let scoped = makeRegex("(?s:.)")
        #expect(findAllValues(scoped, units: [0x0A]).count == 1)
        let after = makeRegex("(?s:x).")
        #expect(findAllValues(after, units: [0x78, 0x0A]).isEmpty)
    }

    @Test
    func markerOnlyClassIsNotEmpty() {
        // `[\uE005]` — every member moves to a pair alternative; the plain
        // class is empty and must not be emitted as `[]` (ICU syntax error).
        let regex = makeRegex("[\\uE005]")
        #expect(regex != 0)
        #expect(findAllValues(regex, units: [0x61, 0xE005, 0x62]).count == 1)
        let rangeRegex = makeRegex("[\\uE800-\\uE801]")
        #expect(findAllValues(rangeRegex, units: [0x61, 0xE800, 0x62]).count == 1)
    }

    @Test
    func propertyMemberCanonicalizationAndCoverage() {
        // `[\p{javaAlphabetic}]` must compile: the member's canonical ICU
        // name is emitted, not the raw `javaAlphabetic` spelling.
        let alphaClass = makeRegex("[\\p{javaAlphabetic}]")
        #expect(findAllValues(alphaClass, units: [0x61, 0x35]).count == 1)
        // `[\p{IsAssigned}]` covers both escape-pair spaces but NOT
        // unassigned scalars like U+0378.
        let assignedClass = makeRegex("[\\p{IsAssigned}]")
        #expect(findAllValues(assignedClass, units: [0x0378]).isEmpty)
        #expect(findAllValues(assignedClass, units: [0x61, 0xD800]).count == 2)
        // `\P{javaDefined}` / `\P{IsAssigned}` = unassigned only: neither the
        // surrogate pair nor the private-use pair may match.
        for pattern in ["\\P{javaDefined}", "\\P{IsAssigned}"] {
            let neg = makeRegex(pattern)
            #expect(findAllValues(neg, units: [0xD800]).isEmpty, "\(pattern) matched a surrogate")
            #expect(findAllValues(neg, units: [0xE005]).isEmpty, "\(pattern) matched private use")
            #expect(findAllValues(neg, units: [0x0378]).count == 1, "\(pattern) missed U+0378")
        }
        // `\p{IsGraph}` includes private-use originals (the \uE801 pair arm)
        // but not surrogates.
        let graph = makeRegex("\\p{IsGraph}")
        #expect(findAllValues(graph, units: [0xE005]).count == 1)
        #expect(findAllValues(graph, units: [0xD800]).isEmpty)
        // `[^\P{L}]` = letters only: the surrogate is neither matched as a
        // unit nor via pair arms, and the letter still matches.
        let negNegated = makeRegex("[^\\P{L}]")
        #expect(findAllValues(negNegated, units: [0x61, 0xD800]).count == 1)
        // `[\P{L}]` matches the surrogate once as a unit.
        let negMember = makeRegex("[\\P{L}]")
        #expect(findAllValues(negMember, units: [0x61, 0xD800]).count == 1)
        // `[^\p{L}]` = non-letters: the surrogate matches once.
        let negOuter = makeRegex("[^\\p{L}]")
        #expect(findAllValues(negOuter, units: [0x61, 0xD800, 0x35]).count == 2)
        // Script Unknown (Zzzz) covers the whole marker space, so its
        // complement covers none of it: `[\P{...}]` must not pair-match.
        for pattern in ["[\\P{IsUnknown}]", "[\\P{sc=Unknown}]", "[\\P{sc=Zzzz}]"] {
            let negated = makeRegex(pattern)
            #expect(findAllValues(negated, units: [0x61, 0xD800, 0xE005]).count == 1,
                    "\(pattern) matched a marker-space unit")
        }
        // `\p{sc=Unknown}` itself covers both marker spaces as whole units.
        let unknownScript = makeRegex("[\\p{sc=Unknown}]")
        #expect(findAllValues(unknownScript, units: [0x61, 0xD800, 0xE005]).count == 2)
        let unknownNegatedOuter = makeRegex("[^\\P{sc=Unknown}]")
        #expect(findAllValues(unknownNegatedOuter, units: [0x61, 0xD800, 0xE005]).count == 2)
    }

    @Test
    func overflowingHexEscapesFailLikeJvm() {
        // `\x{...}` values beyond Int/Unicode range must not wrap around:
        // the escape is left for ICU to reject, matching the JVM's
        // PatternSyntaxException.
        for pattern in ["\\x{FFFFFFFFFFFFFFFFFF}", "\\x{110000}", "[\\x{FFFFFFFFFFFFFFFFFF}]"] {
            var thrown = 0
            let raw = withRuntimeTestScopedFlatString(pattern) { data, length, byteCount, hash in
                kk_regex_create_flat(data, length, byteCount, hash, &thrown)
            }
            #expect(thrown != 0, "expected compile error: \(pattern)")
            #expect(raw == 0)
        }
    }
}

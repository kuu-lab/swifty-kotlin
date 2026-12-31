#if canImport(Testing)
@testable import Runtime
import Testing

private func makeRegex(_ pattern: String) -> Int {
    withRuntimeTestScopedFlatString(pattern) { data, length, byteCount, hash in
        kk_regex_create_flat(data, length, byteCount, hash, nil)
    }
}

private func find(regexRaw: Int, input: String, startIndex: Int = 0) -> Int {
    withRuntimeTestScopedFlatString(input) { data, length, byteCount, hash in
        kk_regex_find_flat(regexRaw, data, length, byteCount, hash, startIndex)
    }
}

@Suite
struct RuntimeRegexAnchorTests {
    private func matchEntire(regexRaw: Int, input: String) -> Int {
        withRuntimeTestScopedFlatString(input) { data, length, byteCount, hash in
            kk_regex_matchEntire_flat(regexRaw, data, length, byteCount, hash)
        }
    }

    private func stringMatches(regexRaw: Int, input: String) -> Bool {
        withRuntimeTestScopedFlatString(input) { data, length, byteCount, hash in
            kk_unbox_bool(kk_string_matches_regex_flat(data, length, byteCount, hash, regexRaw)) == 1
        }
    }

    private func group0(_ matchRaw: Int) -> String {
        runtimeString(__kk_match_result_group_value(matchRaw, 0))
    }

    @Test
    func testAnchoredMatchEntireRequiresWholeString() {
        let regexRaw = makeRegex("^abc$")
        let full = matchEntire(regexRaw: regexRaw, input: "abc")
        let partial = matchEntire(regexRaw: regexRaw, input: "zabc")

        #expect(full != runtimeNullSentinelInt)
        #expect(partial == runtimeNullSentinelInt)
    }

    @Test
    func testEntireStringAlternativesBacktrackToWholeInput() {
        let firstShortRegex = makeRegex("a|ab")
        let secondShortRegex = makeRegex("ab|abc")

        let firstMatch = matchEntire(regexRaw: firstShortRegex, input: "ab")
        let secondMatch = matchEntire(regexRaw: secondShortRegex, input: "abc")

        #expect(firstMatch != runtimeNullSentinelInt)
        #expect(group0(firstMatch) == "ab")
        #expect(secondMatch != runtimeNullSentinelInt)
        #expect(group0(secondMatch) == "abc")
        #expect(stringMatches(regexRaw: firstShortRegex, input: "ab"))
        #expect(stringMatches(regexRaw: secondShortRegex, input: "abc"))
    }

    @Test
    func testWordBoundaryPatternFindsWholeWordOnly() {
        let regexRaw = makeRegex("\\bcat\\b")
        let match = find(regexRaw: regexRaw, input: "a cat naps")
        let noMatch = find(regexRaw: regexRaw, input: "concatenate")

        #expect(match != runtimeNullSentinelInt)
        #expect(group0(match) == "cat")
        #expect(noMatch == runtimeNullSentinelInt)
    }

    @Test
    func testLookaheadPatternMatchesExpectedPrefix() {
        let regexRaw = makeRegex("foo(?=bar)")
        let match = find(regexRaw: regexRaw, input: "foobar")
        let noMatch = find(regexRaw: regexRaw, input: "foobaz")

        #expect(match != runtimeNullSentinelInt)
        #expect(group0(match) == "foo")
        #expect(noMatch == runtimeNullSentinelInt)
    }

    @Test
    func testNextDoesNotTreatCaretAsStartOfRemainder() {
        let regexRaw = makeRegex("^.")
        let match = find(regexRaw: regexRaw, input: "ab")
        #expect(match != runtimeNullSentinelInt)
        #expect(group0(match) == "a")
        #expect(__kk_match_result_next(match) == runtimeNullSentinelInt)
    }

    @Test
    func testNextPreservesWordBoundaryAgainstOriginalInput() {
        let regexRaw = makeRegex("\\b\\w")
        let match = find(regexRaw: regexRaw, input: "ab")
        #expect(match != runtimeNullSentinelInt)
        #expect(group0(match) == "a")
        #expect(__kk_match_result_next(match) == runtimeNullSentinelInt)
    }

    @Test
    func testNextPreservesLookbehindAgainstOriginalInput() {
        let caretLookbehind = makeRegex("(?<=^).")
        let caretMatch = find(regexRaw: caretLookbehind, input: "ab")
        #expect(caretMatch != runtimeNullSentinelInt)
        #expect(group0(caretMatch) == "a")
        #expect(__kk_match_result_next(caretMatch) == runtimeNullSentinelInt)

        let crossingLookbehind = makeRegex("a|(?<=a)b")
        let first = find(regexRaw: crossingLookbehind, input: "ab")
        #expect(group0(first) == "a")
        let next = __kk_match_result_next(first)
        #expect(next != runtimeNullSentinelInt)
        #expect(group0(next) == "b")
        #expect(__kk_match_result_group_start(next, 0) == 1)
    }

    @Test
    func testFindStartsSearchAtUTF16Offset() {
        #expect(group0(find(regexRaw: makeRegex("aa"), input: "aaa", startIndex: 1)) == "aa")
        #expect(find(regexRaw: makeRegex("^a"), input: "aaa", startIndex: 1) == runtimeNullSentinelInt)
        #expect(group0(find(regexRaw: makeRegex("(?<=a)b"), input: "ab", startIndex: 1)) == "b")
        #expect(find(regexRaw: makeRegex("\\ba"), input: "aaa", startIndex: 1) == runtimeNullSentinelInt)
        #expect(group0(find(regexRaw: makeRegex("."), input: "x\u{1F600}y", startIndex: 1)) == "\u{1F600}")
        #expect(find(regexRaw: makeRegex("a"), input: "a", startIndex: 2) == runtimeNullSentinelInt)
    }

    @Test
    func testNextFindsSubsequentUnanchoredMatchWithOriginalOffsets() {
        let regexRaw = makeRegex("\\d+")
        let first = find(regexRaw: regexRaw, input: "a1b22")
        #expect(group0(first) == "1")
        #expect(__kk_match_result_group_start(first, 0) == 1)

        let second = __kk_match_result_next(first)
        #expect(second != runtimeNullSentinelInt)
        #expect(group0(second) == "22")
        #expect(__kk_match_result_group_start(second, 0) == 3)
        #expect(__kk_match_result_group_end(second, 0) == 4)
        #expect(__kk_match_result_next(second) == runtimeNullSentinelInt)
    }

    @Test
    func testNextCanMatchDollarAtEndOfInput() {
        let regexRaw = makeRegex("b|$")
        let first = find(regexRaw: regexRaw, input: "ab")
        #expect(group0(first) == "b")

        let next = __kk_match_result_next(first)
        #expect(next != runtimeNullSentinelInt)
        #expect(group0(next) == "")
        #expect(__kk_match_result_group_start(next, 0) == 2)
        #expect(__kk_match_result_next(next) == runtimeNullSentinelInt)
    }

    @Test
    func testNextHonorsMultilineCaretOnOriginalInput() {
        let regexRaw = withRuntimeTestScopedFlatString("^.") { data, length, byteCount, hash in
            kk_regex_create_with_option_flat(data, length, byteCount, hash, kk_box_int(1), nil)
        }
        let first = find(regexRaw: regexRaw, input: "ab\ncd")
        #expect(group0(first) == "a")

        let next = __kk_match_result_next(first)
        #expect(next != runtimeNullSentinelInt)
        #expect(group0(next) == "c")
        #expect(__kk_match_result_group_start(next, 0) == 3)
        #expect(__kk_match_result_next(next) == runtimeNullSentinelInt)
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeRegexMatchLifetimeTests {
    @Test(arguments: ["a", ""])
    func matchResultKeepsRegexAliveUntilLastResultDrops(pattern: String) throws {
        let input = pattern.isEmpty ? "a" : "aba"
        let regexRaw = makeRegex(pattern)
        try #require(regexRaw != 0)
        var regexRegistered = true
        defer { if regexRegistered { _ = runtimeReleaseObject(regexRaw) } }
        weak var observed = resolveRuntimeHandle(regexRaw, as: RuntimeRegexBox.self)
        try #require(observed != nil)
        let first = find(regexRaw: regexRaw, input: input)
        try #require(first != runtimeNullSentinelInt)
        var firstRegistered = true
        defer { if firstRegistered { _ = runtimeReleaseObject(first) } }
        #expect(__kk_match_result_group_start(first, 0) == 0)
        #expect(runtimeString(__kk_match_result_group_value(first, 0)) == pattern)

        // Retire only the original Regex registration. Never use that raw
        // handle again; the still-registered MatchResult owns its matcher.
        regexRegistered = false
        try #require(runtimeReleaseObject(regexRaw))
        #expect(observed != nil)
        let next = __kk_match_result_next(first)
        try #require(next != runtimeNullSentinelInt)
        var nextRegistered = true
        defer { if nextRegistered { _ = runtimeReleaseObject(next) } }
        #expect(__kk_match_result_group_start(next, 0) == (pattern.isEmpty ? 1 : 2))
        #expect(runtimeString(__kk_match_result_group_value(next, 0)) == pattern)

        firstRegistered = false
        try #require(runtimeReleaseObject(first))
        #expect(observed != nil)
        #expect(__kk_match_result_next(next) == runtimeNullSentinelInt)
        nextRegistered = false
        try #require(runtimeReleaseObject(next))
        #expect(observed == nil)
    }
}

@Suite(.serialized, .runtimeIsolation(.noReset))
struct RuntimeRegexNamedGroupTests {
    private func groupIndex(_ matchRaw: Int, named name: String) -> Int {
        withRuntimeTestScopedFlatString(name) { data, length, byteCount, hash in
            __kk_match_result_group_index_of_name_flat(matchRaw, data, length, byteCount, hash)
        }
    }

    private func hasNamedGroup(_ matchRaw: Int, named name: String) -> Bool {
        Array(name.utf8).withUnsafeBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return false }
            let nameRaw = Int(bitPattern: kk_string_from_utf8(baseAddress, Int32(name.utf8.count)))
            return __kk_match_result_has_named_group(matchRaw, nameRaw) != 0
        }
    }

    @Test
    func testNamedGroupsExposeValuesByName() {
        let regexRaw = makeRegex("(?<lhs>ab)(?<rhs>cd)")
        let matchRaw = find(regexRaw: regexRaw, input: "zzabcdyy")

        let lhsIndex = groupIndex(matchRaw, named: "lhs")
        let rhsIndex = groupIndex(matchRaw, named: "rhs")

        #expect(lhsIndex == 1)
        #expect(rhsIndex == 2)
        #expect(runtimeString(__kk_match_result_group_value(matchRaw, lhsIndex)) == "ab")
        #expect(runtimeString(__kk_match_result_group_value(matchRaw, rhsIndex)) == "cd")
    }

    @Test
    func testMissingNamedGroupReturnsNegativeIndex() {
        let regexRaw = makeRegex("(?<lhs>ab)(?<rhs>cd)")
        let matchRaw = find(regexRaw: regexRaw, input: "zzabcdyy")

        #expect(groupIndex(matchRaw, named: "missing") == -1)
    }

    @Test
    func testDeclaredUnmatchedNamedGroupIsDistinguishedFromMissingGroup() {
        let regexRaw = makeRegex("(?<optional>a)?")
        let matchRaw = find(regexRaw: regexRaw, input: "")

        #expect(hasNamedGroup(matchRaw, named: "optional"))
        #expect(!hasNamedGroup(matchRaw, named: "missing"))
        #expect(groupIndex(matchRaw, named: "optional") == -1)
    }

    @Test
    func testNamedGroupIndicesForMultipleNames() {
        let regexRaw = makeRegex("(?<year>\\d{4})-(?<month>\\d{2})-(?<day>\\d{2})")
        let matchRaw = find(regexRaw: regexRaw, input: "on 2024-05-06.")

        #expect(runtimeString(__kk_match_result_group_value(matchRaw, groupIndex(matchRaw, named: "year"))) == "2024")
        #expect(runtimeString(__kk_match_result_group_value(matchRaw, groupIndex(matchRaw, named: "month"))) == "05")
        #expect(runtimeString(__kk_match_result_group_value(matchRaw, groupIndex(matchRaw, named: "day"))) == "06")
    }

    @Test
    func testPatternBridgeRoundTripsUnnamedPattern() {
        let regexRaw = makeRegex("(\\d+)-(\\d+)")
        let matchRaw = find(regexRaw: regexRaw, input: "12-34")

        #expect(runtimeString(__kk_regex_pattern(regexRaw)) == "(\\d+)-(\\d+)")
        #expect(groupIndex(matchRaw, named: "year") == -1)
    }

    @Test
    func testReplaceExpandsNamedGroupReferences() {
        let regexRaw = makeRegex("(?<year>\\d{4})-(?<month>\\d{2})")
        let resultRaw = kk_string_replace_regex(
            runtimeString("2024-05"),
            regexRaw,
            runtimeString("${month}/${year}"),
            nil
        )
        #expect(runtimeString(resultRaw) == "05/2024")

        let numberedRaw = kk_string_replace_regex(
            runtimeString("2024-05"),
            regexRaw,
            runtimeString("$2/$1"),
            nil
        )
        #expect(runtimeString(numberedRaw) == "05/2024")

        let firstRaw = kk_string_replaceFirst_regex(
            runtimeString("2024-05 2025-06"),
            regexRaw,
            runtimeString("${year}"),
            nil
        )
        #expect(runtimeString(firstRaw) == "2024 2025-06")
    }

    // Pinned Kotlin/JVM 2.4.20: Matcher validates the template only after a match.
    @Test(arguments: [
        ("\\", "character to be escaped is missing", false),
        ("$", "Illegal group reference: group index is missing", false),
        ("${x", "named capturing group is missing trailing '}'", false),
        ("${}", "named capturing group has 0 length name", false),
        ("${missing}", "No group with name {missing}", false),
        ("$x", "Illegal group reference", false),
        ("$2", "No group 2", true),
    ])
    func replacementTemplateFailuresKeepTypedMessages(template: String, message: String, missingIndex: Bool) throws {
        let regex = makeRegex("(?<x>a)")
        let regexRoot = RuntimeGCRootedValue(regex)
        let input = runtimeString("aa")
        let inputRoot = RuntimeGCRootedValue(input)
        let noMatch = runtimeString("bb")
        let noMatchRoot = RuntimeGCRootedValue(noMatch)
        let replacement = runtimeString(template)
        let replacementRoot = RuntimeGCRootedValue(replacement)
        let valid = runtimeString("[$1]")
        let validRoot = RuntimeGCRootedValue(valid)
        defer { withExtendedLifetime([regexRoot, inputRoot, noMatchRoot, replacementRoot, validRoot]) {} }
        let operations: [(Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int] = [
            kk_string_replace_regex, kk_string_replaceFirst_regex,
        ]
        for (index, apply) in operations.enumerated() {
            let first = index == 1
            var thrown = 999
            #expect(apply(input, regex, replacement, &thrown) == 0)
            let box = try #require(runtimeThrowableBox(from: thrown))
            if missingIndex {
                #expect(box is RuntimeIndexOutOfBoundsExceptionBox)
            } else {
                #expect(box is RuntimeIllegalArgumentExceptionBox)
            }
            #expect(box.message == message)
            #expect(runtimeString(apply(noMatch, regex, replacement, &thrown)) == "bb")
            #expect(thrown == 0)
            #expect(runtimeString(apply(input, regex, valid, nil)) == (first ? "[a]a" : "[a][a]"))
        }
    }
}
#endif

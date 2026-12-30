#if canImport(Testing)
@testable import Runtime
import Testing

@Suite(.serialized, .runtimeIsolation(.noReset))
struct RuntimeRegexNamedGroupTests {
    private func makeRegex(_ pattern: String) -> Int {
        withRuntimeTestScopedFlatString(pattern) { data, length, byteCount, hash in
            kk_regex_create_flat(data, length, byteCount, hash, nil)
        }
    }

    private func find(regexRaw: Int, input: String) -> Int {
        withRuntimeTestScopedFlatString(input) { data, length, byteCount, hash in
            kk_regex_find_flat(regexRaw, data, length, byteCount, hash, 0)
        }
    }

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
            makeStringRaw("2024-05"),
            regexRaw,
            makeStringRaw("${month}/${year}"),
            nil
        )
        #expect(runtimeString(resultRaw) == "05/2024")

        let numberedRaw = kk_string_replace_regex(
            makeStringRaw("2024-05"),
            regexRaw,
            makeStringRaw("$2/$1"),
            nil
        )
        #expect(runtimeString(numberedRaw) == "05/2024")

        let firstRaw = kk_string_replaceFirst_regex(
            makeStringRaw("2024-05 2025-06"),
            regexRaw,
            makeStringRaw("${year}"),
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
        let input = makeStringRaw("aa")
        let inputRoot = RuntimeGCRootedValue(input)
        let noMatch = makeStringRaw("bb")
        let noMatchRoot = RuntimeGCRootedValue(noMatch)
        let replacement = makeStringRaw(template)
        let replacementRoot = RuntimeGCRootedValue(replacement)
        let valid = makeStringRaw("[$1]")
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

    private func makeStringRaw(_ value: String) -> Int {
        value.withCString { cstr in
            cstr.withMemoryRebound(to: UInt8.self, capacity: value.utf8.count) { pointer in
                Int(bitPattern: kk_string_from_utf8(pointer, Int32(value.utf8.count)))
            }
        }
    }
}
#endif

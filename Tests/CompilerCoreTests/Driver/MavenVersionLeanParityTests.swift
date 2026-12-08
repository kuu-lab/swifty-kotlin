#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.MavenVersionLeanParity")
struct MavenVersionLeanParityTests {
    @Test
    func comparisonsMatchLegacySwift() {
        let versions = [
            "", ".-_+", "0", "00", "1", "1.0", "1.0.0", "01+00", "1__0", "1.0.2", "1.0.10",
            "1dev", "1-DEV", "1-alpha1", "1_ALPHA01", "1-beta02", "1-milestone", "1-rc1", "1.RC.01",
            "1-snapshot", "1-final", "1-ga", "1-release", "1-sp", "1-sp.1", "1-rc1.0",
            String(Int.max), String(Int.max) + "0", "1.\(Int.max)", "1.\(Int.max)0",
            "1-É", "1-e\u{301}", "1-\u{100}", "1-z", "1-İ", "1-i\u{307}", "1-K", "1-k",
            "1-ς", "1-Σ", "1-ß", "1-🙂", "1-١", "1-１", "1️⃣", "1-\u{0}a", "1-\u{0}b",
            "1-\u{301}rc", "1-a2\u{301}", "1-\u{F900}", "1-\u{8C48}",
        ]
        for lhs in versions {
            for rhs in versions {
                #expect(MavenVersion.compare(lhs, rhs) == LegacyMavenVersion.compare(lhs, rhs),
                        "\(String(reflecting: lhs)) versus \(String(reflecting: rhs))")
            }
        }
    }

    @Test
    func candidateOrderAndFirstWinnerMatchLegacySwift() {
        let lists = [
            ["1-alpha01", "1-rc1", "1.0", "01_00", "1.0-rc", "1.0-sp"],
            ["01_00", "1.0", "1-rc99", "0.9", "1-\(Int.max)0"],
            ["1.0", "01_00", "1-rc99", "0.9", "1-\(Int.max)0"],
            ["1-dev", "1-milestone", "1-alpha", "1-beta", "1-BETA", "1-RC1", "1-rc01"],
        ]
        for candidates in lists {
            let expected = candidates.sorted { LegacyMavenVersion.compare($0, $1) == .orderedDescending }
            let actual = candidates.sorted { MavenVersion.isNewer($0, than: $1) }
            #expect(actual == expected)
            let selected = candidates.dropFirst().reduce(candidates[0]) { selected, candidate in
                MavenVersion.isNewer(candidate, than: selected) ? candidate : selected
            }
            #expect(selected == expected.first)
        }
    }

    @Test
    func unicodeTokenEncodingBoundariesAreCanonical() {
        #expect(MavenVersion.encode("1-É") == MavenVersion.encode("1-e\u{301}"))
        #expect(MavenVersion.encode("1-Ä") == MavenVersion.encode("1-a\u{308}"))
        #expect(MavenVersion.encode("1-İ") == MavenVersion.encode("1-i\u{307}"))
        #expect(MavenVersion.encode("1-ﬁ") != MavenVersion.encode("1-fi"))
        #expect(MavenVersion.encode("1️⃣").first != 0)
        #expect(MavenVersion.encode("") == [])
        #expect(MavenVersion.encode(".-_+") == [])
    }
}

/// The pre-migration Swift implementation, kept here for differential testing.
private enum LegacyMavenVersion {
    static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = parts(lhs), right = parts(rhs)
        for index in 0..<min(left.count, right.count) {
            let result = compare(part: left[index], right[index])
            if result != .orderedSame { return result }
        }
        if left.count == right.count { return .orderedSame }
        let longerIsLeft = left.count > right.count
        let extra = longerIsLeft ? left[right.count] : right[left.count]
        let longerWins = Int(extra) != nil
        return longerIsLeft == longerWins ? .orderedDescending : .orderedAscending
    }

    private static func parts(_ version: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var currentIsDigit: Bool?
        for character in version {
            if ".-_+".contains(character) {
                if !current.isEmpty { parts.append(current) }
                current = ""
                currentIsDigit = nil
                continue
            }
            let isDigit = character.isASCII && character.isNumber
            if let previous = currentIsDigit, previous != isDigit, !current.isEmpty {
                parts.append(current)
                current = ""
            }
            current.append(character)
            currentIsDigit = isDigit
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    private static func compare(part lhs: String, _ rhs: String) -> ComparisonResult {
        switch (Int(lhs), Int(rhs)) {
        case let (left?, right?):
            return left == right ? .orderedSame : (left < right ? .orderedAscending : .orderedDescending)
        case (.some, nil): return .orderedDescending
        case (nil, .some): return .orderedAscending
        case (nil, nil):
            let left = rank(lhs), right = rank(rhs)
            if left != right { return left < right ? .orderedAscending : .orderedDescending }
            let l = lhs.lowercased(), r = rhs.lowercased()
            return l == r ? .orderedSame : (l < r ? .orderedAscending : .orderedDescending)
        }
    }

    private static func rank(_ word: String) -> Int {
        switch word.lowercased() {
        case "dev": 0
        case "rc": 2
        case "snapshot": 3
        case "final": 4
        case "ga": 5
        case "release": 6
        case "sp": 7
        default: 1
        }
    }
}
#endif

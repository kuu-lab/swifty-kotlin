@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JavaPropertiesLeanParityTests {
    @Test
    func targetedCasesMatchLegacySwift() throws {
        let cases = [
            "",
            "\n",
            "\r",
            "\r\n",
            "# comment\n! bang comment\n",
            "key=value",
            "key : value",
            "key\t=\tvalue",
            "a=one\r\nb:two\rthree three\r",
            "a=1\na=2\n",
            "key=one\\\n  two",
            "key=one\\\n  #continued\nnext=ok",
            "key=one\\\n\t!continued\r\nnext=ok",
            "key=one\\\\\nnext=two",
            #"escaped\=equals=value"#,
            #"escaped\:colon=value"#,
            #"escaped\ space=value"#,
            "escaped\\\ttab=value",
            "esc=a\\tb\\nc\\rd\\fe\\\\f\\z",
            #"name=\u0041\uD83D\uDE00"#,
            #"name=\u"#,
            #"name=\u1"#,
            #"name=\u12"#,
            #"name=\u123"#,
            #"name=\uZZZZ"#,
            "trailing\\",
            "\\\n\n",
            "\\\n \t\u{0C}\n",
            "=value",
            "key",
            " key   value with spaces",
            "😀=smile\né=combined",
        ]
        for text in cases {
            try expectParity(text)
        }
    }

    @Test
    func deterministicMutationCorpusMatchesLegacySwift() throws {
        let alphabet: [Character] = ["a", "=", " ", "\t", ":", "\\", "u", "0", "F", "\n", "#", "!", "\r"]
        var state: UInt64 = 0x4952_2026_1203
        for caseIndex in 0 ..< 400 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let length = Int((state >> 32) % 13)
            var text = ""
            for _ in 0 ..< length {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                text.append(alphabet[Int((state >> 32) % UInt64(alphabet.count))])
            }
            try expectParity(text, label: "mutation case \(caseIndex): \(text.debugDescription)")
        }
    }

    private func expectParity(_ text: String, label: String? = nil) throws {
        let expected = outcome { try LegacyJavaProperties.parse(text) }
        let actual = outcome { try JavaProperties.parse(text) }
        #expect(actual == expected, Comment(rawValue: label ?? "input: \(text.debugDescription)"))
    }

    private func outcome(
        _ parse: () throws -> [(key: String, value: String)]
    ) -> Result<[[String]], KlibFormatError> {
        do {
            return .success(try parse().map { [$0.key, $0.value] })
        } catch let error as KlibFormatError {
            return .failure(error)
        } catch {
            Issue.record("unexpected error: \(error)")
            return .failure(.invalidManifest("unexpected error"))
        }
    }
}

/// The pre-migration Swift implementation, kept here for differential testing.
private enum LegacyJavaProperties {
    static func parse(_ text: String) throws -> [(key: String, value: String)] {
        var pairs: [(String, String)] = []
        var logical = ""
        var continuation = false

        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        for physicalLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = String(physicalLine)
            if line.hasSuffix("\r") { line.removeLast() }
            if continuation {
                logical += line.drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{0C}" })
            } else {
                line = String(line.drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{0C}" }))
                if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("!") {
                    continue
                }
                logical = line
            }
            if hasContinuation(logical) {
                logical.removeLast()
                continuation = true
                continue
            }
            continuation = false
            pairs.append(try splitProperty(logical))
        }
        if continuation && !logical.isEmpty {
            pairs.append(try splitProperty(logical))
        }
        return pairs
    }

    private static func hasContinuation(_ line: String) -> Bool {
        var backslashes = 0
        for ch in line.reversed() {
            guard ch == "\\" else { break }
            backslashes += 1
        }
        return backslashes % 2 == 1
    }

    private static func splitProperty(_ line: String) throws -> (key: String, value: String) {
        var keyEnd = line.startIndex
        var escaped = false
        scan: while keyEnd < line.endIndex {
            let ch = line[keyEnd]
            if escaped {
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "=" || ch == ":" || ch == " " || ch == "\t" || ch == "\u{0C}" {
                break
            }
            keyEnd = line.index(after: keyEnd)
        }
        var valueStart = keyEnd
        while valueStart < line.endIndex, isWhitespace(line[valueStart]) {
            valueStart = line.index(after: valueStart)
        }
        if valueStart < line.endIndex, line[valueStart] == "=" || line[valueStart] == ":" {
            valueStart = line.index(after: valueStart)
        }
        while valueStart < line.endIndex, isWhitespace(line[valueStart]) {
            valueStart = line.index(after: valueStart)
        }
        return try (unescape(String(line[..<keyEnd])), unescape(String(line[valueStart...])))
    }

    private static func isWhitespace(_ ch: Character) -> Bool {
        ch == " " || ch == "\t" || ch == "\u{0C}"
    }

    private static func unescape(_ string: String) throws -> String {
        guard string.contains("\\") else { return string }
        var result: [UInt16] = []
        var i = string.startIndex
        while i < string.endIndex {
            let ch = string[i]
            guard ch == "\\", string.index(after: i) < string.endIndex else {
                result.append(contentsOf: String(ch).utf16)
                i = string.index(after: i)
                continue
            }
            i = string.index(after: i)
            let esc = string[i]
            i = string.index(after: i)
            switch esc {
            case "t": result.append(9)
            case "n": result.append(10)
            case "r": result.append(13)
            case "f": result.append(12)
            case "u":
                var code = 0
                for _ in 0 ..< 4 {
                    guard i < string.endIndex, string[i].isASCII,
                          let digit = string[i].hexDigitValue else {
                        throw KlibFormatError.invalidManifest("malformed Unicode escape")
                    }
                    code = code * 16 + digit
                    i = string.index(after: i)
                }
                result.append(UInt16(code))
            default:
                result.append(contentsOf: String(esc).utf16)
            }
        }
        return String(decoding: result, as: UTF16.self)
    }
}

@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeStringSearchTests {
    @Test(arguments: [false, true])
    func searchMatchesUTF16Windows(registered: Bool) {
        let cases: [(String, [String])] = [
            ("", ["", "x"]),
            ("abababaca", ["", "a", "aba", "ababaca", "abac", "abcd", "abababacaa"]),
            ("\u{0}AaA\u{0}a", ["a", "A", "Aa", "A\u{0}", "\u{0}a"]),
            ("日本語と日本語", ["", "日本", "語", "本語", "言", "a"]),
            ("e\u{301}é", ["e\u{301}", "é", "\u{301}", "e", "E"]),
            ("\u{1F600}x\u{1F600}", [
                "\u{1F600}", "x", "x\u{1F600}",
                runtimeKotlinStringFromUTF16CodeUnits([0xDE00]),
                runtimeKotlinStringFromUTF16CodeUnits([0xDE00, 0x78, 0xD83D]),
            ]),
            (runtimeKotlinStringFromUTF16CodeUnits([0xD800, 0xE800, 0xE600, 0xDE00]), [
                runtimeKotlinStringFromUTF16CodeUnits([0xDE00]),
                runtimeKotlinStringFromUTF16CodeUnits([0xD800, 0xE800]),
                runtimeKotlinStringFromUTF16CodeUnits([0xE800, 0xE600]),
            ]),
        ]
        func withFlat(
            _ value: String, _ body: (UnsafePointer<UInt8>?, Int, Int, Int) -> Void
        ) {
            if registered {
                withRuntimeTestRegisteredFlatString(value, body)
            } else {
                withRuntimeTestScopedFlatString(value, body)
            }
        }
        for (text, needles) in cases {
            let source = runtimeKotlinStringUTF16CodeUnits(text)
            withFlat(text) { data, length, bytes, hash in
                for pattern in needles {
                    let needle = runtimeKotlinStringUTF16CodeUnits(pattern)
                    let matches = (0 ... source.count).filter { source[$0...].starts(with: needle) }
                    withFlat(pattern) { n, nl, nb, nh in
                        for start in [Int.min, Int.max] + Array(-1 ... source.count + 1) {
                            let first = matches.first { $0 >= min(start, source.count) } ?? -1
                            let last = matches.last { $0 <= start } ?? -1
                            #expect(__kk_string_search_flat(data, length, bytes, hash, n, nl, nb, nh, start, 0) == first)
                            #expect(__kk_string_search_flat(data, length, bytes, hash, n, nl, nb, nh, start, 1) == last)
                        }
                    }
                }
            }
        }
    }
}

@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ExperimentalOptInMarkerNamesTests {
    @Test
    func preservesCaptureOrderAcrossArguments() {
        let values = [
            "[pkg.First::class, _Second :: class, pkg.First::class]",
            "99..Third.\u{85}::\u{3000}classFourth::classified",
            "\u{0}é𝄞Fifth::class, pkg.First::class; _second::class",
            "Unfinished",
            "::class",
        ]
        #expect(LeanParser.optInMarkerNames(in: values) == [
            "pkg.First", "_Second", "Third.", "Fourth", "Fifth", "_second",
        ])
    }

    @Test
    func agreesWithPreviousRegexOnCaptureBoundaries() throws {
        let regex = try NSRegularExpression(pattern: #"([A-Za-z_][A-Za-z0-9_\.]*)\s*::\s*class"#)
        let names = ["pkg.Marker", " _M0.", "42..Alias", "ÅMarker", "𝄞", "x-y", "ABC_9.T"]
        let gaps = [
            "", " ", "\t", "\n", "\r\n", "\u{000B}", "\u{000C}", "\u{0085}", "\u{00A0}",
            "\u{1680}", "\u{2000}", "\u{200A}", "\u{2028}", "\u{2029}", "\u{202F}",
            "\u{205F}", "\u{3000}", "\u{180E}", "\u{200B}", "\u{FEFF}",
        ]
        for name in names {
            for gap in gaps {
                for suffix in ["class", "classes", "Class", "clas"] {
                    let values = [
                        "(\(name)\(gap)::\(gap)\(suffix), Next::class\(name)::class)",
                        "\(name)::class, Next::class",
                        "Separate\(gap)", "::class",
                    ]
                    var seen: Set<String> = []
                    let expected = values.flatMap { value in
                        let nsValue = value as NSString
                        return regex.matches(in: value, range: NSRange(location: 0, length: nsValue.length))
                            .map { nsValue.substring(with: $0.range(at: 1)) }
                    }.filter { seen.insert($0).inserted }
                    #expect(LeanParser.optInMarkerNames(in: values) == expected)
                }
            }
        }
        #expect(LeanParser.optInMarkerNames(in: []) == [])
        #expect(LeanParser.optInMarkerNames(in: ["", "", ""]) == [])
    }

    @Test
    func acceptsNamedOptInWithQualifiedMarker() throws {
        _ = try semaContext(from: """
        @ExperimentalVersionOverloading
        annotation class Versioned

        @RequiresOptIn
        annotation class Other

        @OptIn(markerClass = [Other::class, kotlin.ExperimentalVersionOverloading::class])
        @Versioned
        fun api() {}
        """, includeStdlib: false)
    }
}

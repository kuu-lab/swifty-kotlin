@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MatchResultPropertyResolutionTests {
    @Test func propertiesAndNextKeepTheirNullableResultTypes() throws {
        let ctx = try semaContext(from: """
        fun value(match: MatchResult?): String? = match?.value
        fun groups(match: MatchResult?): List<String>? = match?.groupValues
        fun next(match: MatchResult?): MatchResult? = match?.next()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func propertiesCannotBeCalledAsFunctions() throws {
        _ = try semaContext(from: """
        fun invalid(match: MatchResult) {
            match.value()
            match.groupValues()
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "value"),
            .error("KSWIFTK-SEMA-0024", containing: "groupValues"),
        ], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

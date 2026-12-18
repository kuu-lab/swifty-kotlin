#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func annotatedEnumEntriesAndFollowingMembersStaySeparate() {
        let parsed = parse("""
        enum class Color {
            @A @B(1) RED,
            @pkg.C GREEN;
            @D fun channel() = 1
        }
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .enumEntry }.count == 2)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

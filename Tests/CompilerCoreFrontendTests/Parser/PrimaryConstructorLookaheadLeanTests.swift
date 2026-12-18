#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func primaryConstructorLookaheadKeepsFollowingDeclarationSeparate() {
        let parsed = parse("""
        class Box @A private @B(1) constructor(val value: Int)
        fun next() = 0
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .classDecl }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

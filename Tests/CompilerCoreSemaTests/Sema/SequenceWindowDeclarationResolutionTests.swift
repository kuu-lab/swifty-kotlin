@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceWindowDeclarationResolutionTests {
    @Test(arguments: ["windowed", "chunked"])
    func bareWindowingRequiresDeclaration(member: String) throws {
        let ctx = try semaContext(from: """
        fun scalar(xs: Sequence<Int>) = xs.\(member)(2)
        fun transform(xs: Sequence<Int>) = xs.\(member)(2) { "x" }
        fun typed(xs: Sequence<Int>, callback: (List<Int>) -> String) = xs.\(member)(size = 2, transform = callback)
        fun safe(xs: Sequence<Int>?) = xs?.\(member)(2)
        fun marker() = (1..4).toList().asSequence().\(member)(2)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 5)
    }

    @Test
    func visibleDeclarationsRemainOrdinaryWithoutBundledSource() throws {
        let ctx = try semaContext(from: """
        fun Sequence<Int>.windowed(label: String): String = label
        fun Sequence<Int>.chunked(label: String): String = label
        fun named(xs: Sequence<Int>): String = xs.windowed(label = "window")
        fun safe(xs: Sequence<Int>?): String? = xs?.chunked(label = "chunk")
        fun local(xs: Sequence<Int>): String {
            fun Sequence<Int>.windowed(label: Int): String = "local"
            return xs.windowed(label = 2)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for member in ["windowed", "chunked"] {
            let ids = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                switch ast.arena.expr(id) {
                case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                    return ctx.interner.resolve(callee) == member ? id : nil
                default:
                    return nil
                }
            }
            #expect(ids.count == (member == "windowed" ? 2 : 1))
            for id in ids {
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
            }
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionJoinDeclarationResolutionTests {
    @Test
    func bareJoinRequiresAVisibleDeclaration() throws {
        let ctx = try semaContext(from: """
        fun list(xs: List<Int>) = xs.joinToString()
        fun named(xs: List<Int>) = xs.joinToString(prefix = "<", postfix = ">")
        fun transform(xs: List<Int>) = xs.joinToString { it.toString() }
        fun typed(xs: List<Int>, f: (Int) -> String) = xs.joinToString(transform = f)
        fun safe(xs: List<Int>?) = xs?.joinToString()
        fun iterable(xs: Iterable<Int>) = xs.joinToString()
        fun sequence(xs: Sequence<Int>) = xs.joinToString()
        fun array(xs: Array<Int>) = xs.joinToString()
        fun primitive(xs: IntArray) = xs.joinToString()
        fun chars(xs: List<Char>) = xs.joinToString()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 10)
    }

    @Test
    func declaredJoinUsesOrdinarySelectionWithoutBundledSource() throws {
        let ctx = try semaContext(from: """
        fun List<Int>.joinToString(label: String): String = label
        fun Array<Int>.joinToString(label: String): String = label
        fun named(xs: List<Int>): String = xs.joinToString(label = "list")
        fun safe(xs: Array<Int>?): String? = xs?.joinToString(label = "array")
        fun local(xs: List<Int>): String {
            fun List<Int>.joinToString(label: Int): String = "local"
            return xs.joinToString(label = 2)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                return ctx.interner.resolve(callee) == "joinToString" ? id : nil
            default:
                return nil
            }
        }
        #expect(ids.count == 3)
        for id in ids {
            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharArrayConcatResolutionTests {
    @Test
    func concatRequiresADeclarationWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun direct(values: CharArray): String = values.concatToString()
        fun safe(values: CharArray?): String? = values?.concatToString()
        fun ints(values: IntArray) = values.concatToString()
        fun boxed(values: Array<Char>) = values.concatToString()
        fun wrongLabel(values: CharArray) = values.concatToString(index = 0)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'concatToString'", count: 5)], includeStdlib: false)
    }

    @Test
    func localAndLexicalConcatExtensionsResolveWithoutStdlib() throws {
        _ = try kirContext(from: """
        fun CharArray.concatToString(): Int = 7
        fun direct(values: CharArray): Int = values.concatToString()
        fun safe(values: CharArray?): Int? = values?.concatToString()
        fun lexical(values: IntArray): String {
            fun IntArray.concatToString(): String = "lexical"
            return values.concatToString()
        }
        """, includeStdlib: false)
    }

    @Test
    func actualCharArrayOverloadsResolveFromKotlinText() throws {
        let context = try semaContext(from: """
        fun direct(values: CharArray): String = values.concatToString()
        fun sliced(values: CharArray): String = values.concatToString(endIndex = 2, startIndex = 1)
        fun safe(values: CharArray?): String? = values?.concatToString()
        """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern("concatToString")
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expr in
            switch expr {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == name
            default:
                return false
            }
        }
        let fqName = ["kotlin", "text", "concatToString"].map(context.interner.intern)
        #expect(calls.count == 3)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName == fqName)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
        }
    }
}

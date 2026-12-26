@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ScalarDropDeclarationResolutionTests {
    @Test
    func declaredDropPreservesReceiverAndNamedArgumentTypes() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.drop(n = 1)
        fun iterable(value: Iterable<String>): List<String> = value.drop(n = 1)
        fun set(value: Set<String>): List<String> = value.drop(n = 1)
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.drop(n = 1)
        fun array(value: Array<out String>): List<String> = value.drop(n = 1)
        fun primitive(value: IntArray): List<Int> = value.drop(n = 1)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("drop")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func rejectsWrongLabelsTypesAndMissingDeclaration() throws {
        _ = try semaContext(from: """
        fun a(value: List<Int>) = value.drop(wrong = 1)
        fun b(value: Iterable<Int>) = value.drop("not a count")
        fun c(value: Sequence<Int>) = value.drop(wrong = 1)
        """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.drop(1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "drop")])
    }

    @Test
    func aliasUserExtensionAndDropWhileRemainIndependent() throws {
        _ = try semaContext(from: """
        import kotlin.collections.drop as skip
        fun List<Int>.drop(reason: String): String = reason
        fun alias(values: Array<Int>): List<Int> = values.skip(n = 1)
        fun local(values: List<Int>): String = values.drop(reason = "user")
        fun whileOperation(values: Iterable<Int>): List<Int> = values.dropWhile { it < 2 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

@Suite
struct ScalarTakeDeclarationResolutionTests {
    @Test
    func declaredTakePreservesReceiverAndNamedArgumentTypes() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.take(n = 1)
        fun iterable(value: Iterable<String>): List<String> = value.take(n = 1)
        fun set(value: Set<String>): List<String> = value.take(n = 1)
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.take(n = 1)
        fun array(value: Array<out String>): List<String> = value.take(n = 1)
        fun primitive(value: IntArray): List<Int> = value.take(n = 1)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("take")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    @Test
    func rejectsWrongLabelsTypesAndMissingDeclaration() throws {
        _ = try semaContext(from: """
        fun a(value: List<Int>) = value.take(wrong = 1)
        fun b(value: Iterable<Int>) = value.take("not a count")
        fun c(value: Sequence<Int>) = value.take(wrong = 1)
        """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.take(1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "take")])
    }

    @Test
    func aliasUserExtensionAndTakeWhileRemainIndependent() throws {
        _ = try semaContext(from: """
        import kotlin.collections.take as firstItems
        fun alias(values: Array<Int>): List<Int> = values.firstItems(n = 1)
        fun whileOperation(values: Iterable<Int>): List<Int> = values.takeWhile { it < 2 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        class Wrapped(private val data: List<Int>) : List<Int> by data
        fun Wrapped.take(reason: String): String = reason
        fun local(values: Wrapped): String = values.take(reason = "user")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

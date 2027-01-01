@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListForEachDeclarationTests {
    private let declaration = """
    inline fun <T> Iterable<T>.forEach(action: (T) -> Unit) {}
    """

    @Test
    func listReceiversRequireAVisibleDeclaration() throws {
        _ = try semaContext(from: """
        fun opaque(values: List<Int>, action: (Int) -> Unit) = values.forEach(action)
        fun safe(values: List<Int>?, action: (Int) -> Unit) = values?.forEach(action)
        fun contextual(values: List<Int>) = values.forEach { n -> }
        fun mutable(values: MutableList<Int>, action: (Int) -> Unit) = values.forEach(action)
        fun <T : List<Int>> bounded(values: T, action: (Int) -> Unit) = values.forEach(action)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "forEach", count: 5)], includeStdlib: false)
    }

    @Test
    func declaredIterableExtensionBindsAllCallbackForms() throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun consume(value: Int) {}
        fun opaque(values: List<Int>, action: (Int) -> Unit) = values.forEach(action)
        fun safe(values: List<Int>?, action: (Int) -> Unit) = values?.forEach(action)
        fun contextual(values: List<Int>) = values.forEach { consume(it) }
        fun reference(values: List<Int>) = values.forEach(action = ::consume)
        fun mutable(values: MutableList<Int>, action: (Int) -> Unit) = values.forEach(action)
        fun <T : List<Int>> bounded(values: T, action: (Int) -> Unit) = values.forEach(action)
        fun find(values: List<Int>): Int {
            values.forEach { if (it > 1) return it }
            return -1
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let chosen = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("forEach")]))
        let calls = sema.bindings.callBindings.values.filter { $0.chosenCallee == chosen }
        #expect(calls.count == 7)
        #expect(calls.allSatisfy { $0.substitutedTypeArguments == [sema.types.intType] })
        #expect(calls.allSatisfy { $0.parameterMapping == [0: 0] })
    }

    @Test
    func lexicalExtensionKeepsItsOwnReturnType() throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun consume(value: Int) {}
        fun probe(values: List<Int>, action: (Int) -> Unit) {
            fun List<Int>.forEach(block: (Int) -> Unit): String = "local"
            val literal: String = values.forEach(block = { consume(it) })
            val opaque: String = values.forEach(block = action)
            val reference: String = values.forEach(block = ::consume)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let selected = sema.bindings.callBindings.values.compactMap { sema.symbols.symbol($0.chosenCallee) }
            .filter { $0.name == names.forEach }
        #expect(selected.count == 3)
        #expect(selected.allSatisfy { $0.flags.contains(.localFunction) })
    }

    @Test
    func declaredCallbackRejectsInvalidArguments() throws {
        _ = try semaContext(from: """
        \(declaration)
        fun wrong(values: List<Int>, callback: (String) -> Unit) = values.forEach(callback)
        fun wrongType(values: List<Int>) = values.forEach<String> { }
        fun missing(values: List<Int>) = values.forEach()
        fun extra(values: List<Int>, callback: (Int) -> Unit) = values.forEach(callback, callback)
        """, expecting: [
            .error("KSWIFTK-TYPE-0001", containing: "String", count: 2),
            .error("KSWIFTK-SEMA-0480", containing: "No value passed for parameter 'action'"),
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
        ], includeStdlib: false)
    }
}

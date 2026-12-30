@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InheritedContravariantExtensionProjectionTests {
    private static let declarations = """
        interface Read<out E>
        open class Parent<T>
        open class Child<X>: Parent<X>()
        class Grand<X>: Child<X>()
        class NullableChild<X>: Parent<X?>()
        class Bounded<X: Any>: Parent<X>()
        fun <T> Parent<in T>.write(source: Read<T>): Boolean = true
        """
    @Test
    func liftedProjectedReceiversKeepWritableLowerBounds() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun out(c: Child<out Int>, e: Read<Nothing>) = c.write(e)
            fun star(c: Grand<*>, e: Read<Nothing>) = c.write(e)
            fun normal(c: Child<Int>, e: Read<Int>) = c.write(e)
            fun contravariant(c: Child<in Int>, e: Read<Int>) = c.write(e)
            fun nullable(c: NullableChild<out Int>, e: Read<Nothing?>) = c.write(e)
            fun nullableIn(c: Child<in Int?>, e: Read<Int?>) = c.write(e)
            fun bounded(c: Bounded<*>, e: Read<Nothing>) = c.write(e)
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let selected = sema.bindings.callBindings.compactMap { id, binding -> [TypeID]? in
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["write"]
            else { return nil }
            return binding.substitutedTypeArguments
        }
        #expect(selected.count == 7)
        #expect(selected.filter { $0 == [sema.types.nothingType] }.count == 3)
        #expect(selected.filter { $0 == [sema.types.nullableNothingType] }.count == 1)
        #expect(selected.filter { $0 == [sema.types.intType] }.count == 2)
        #expect(selected.filter { $0 == [sema.types.makeNullable(sema.types.intType)] }.count == 1)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func liftedProjectedReceiversRejectNonBottomWrites() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
            fun out(c: Child<out Int>, e: Read<Int>) = c.write(e)
            fun star(c: Grand<*>, e: Read<Int>) = c.write(e)
            fun nullableUpper(c: Child<out Int?>, e: Read<Nothing?>) = c.write(e)
            fun explicit(c: Grand<*>, e: Read<Int>) = c.write<Int>(e)
            fun invalidIn(c: Child<in Int>, e: Read<Nothing?>) = c.write(e)
            fun invalidBound(c: Bounded<*>, e: Read<Int>) = c.write(e)
            """, expecting: [.error(count: 6)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 6)
    }

    @Test
    func nestedContravarianceRetainsNullableReadableUpperBound() throws {
        let declarations = """
            interface Read<out E>
            interface Consumer<in E>
            open class Parent<T>
            class Nested<X>: Parent<Consumer<X>>()
            fun <T> Parent<in T>.write(source: Read<T>) {}
            """
        _ = try kirContext(from: declarations + "\n" + """
            fun good(c: Nested<out Int?>, e: Read<Consumer<Any?>>) = c.write(e)
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = try semaContext(from: declarations + "\n" + """
            fun bad(c: Nested<out Int?>, e: Read<Consumer<Any>>) = c.write(e)
            """, expecting: [.error(count: 1)], includeStdlib: false)
    }

    @Test
    func unrelatedInheritedReadAndInvariantExtensionPathsRetainTheirBindings() throws {
        _ = try kirContext(from: """
            interface Mark
            interface Source<out T> { val value: T }
            class Derived<out T: Mark>(override val value: T): Source<T>
            open class Container<T>
            class Nested<X>: Container<X>()
            fun <T> Source<T>.read(): T = value
            fun <T> Container<T>.preserve(): Container<T> = this
            fun readStar(source: Derived<*>): Mark = source.read()
            fun preserve(n: Nested<out Int>): Container<out Int> = n.preserve()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
    }
}

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CompilerPluginLombokTests {
    @Test
    func lombokSignatureSelectionSuppressesDuplicatesAndBindsGeneratedConstructor() throws {
        let stubs = """
        package lombok
        annotation class AllArgsConstructor
        annotation class Getter
        """
        let source = """
        import lombok.AllArgsConstructor
        import lombok.Getter

        @AllArgsConstructor
        class Existing {
            val value: Int = 0
            constructor(text: String) {}
        }

        @Getter
        class Accessors {
            val supplied: Int = 0
            val overloaded: Int = 0
            fun getSupplied(): Int = 1
            fun getOverloaded(index: Int): Int = index
        }

        interface Marker
        open class Parent(val value: Int) {
            constructor() : this(0)
        }

        @AllArgsConstructor
        class Child : Marker, Parent(1) {
            val childValue: Int = 0
        }

        fun use(): Int = Accessors().getOverloaded()
        """
        let ctx = try semaContext(from: [stubs, source], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols

        func lookup(_ name: String) throws -> SymbolID {
            try #require(symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }

        let existing = try lookup("Existing")
        let existingInfo = try #require(sema.lombokClasses[existing])
        #expect(existingInfo.constructorSymbols.isEmpty)

        let accessors = try lookup("Accessors")
        let accessorInfo = try #require(sema.lombokClasses[accessors])
        let generatedNames = accessorInfo.methodSymbols.compactMap { symbols.symbol($0) }.map {
            ctx.interner.resolve($0.name)
        }
        #expect(generatedNames == ["getOverloaded"])

        let child = try lookup("Child")
        let parent = try lookup("Parent")
        let childInfo = try #require(sema.lombokClasses[child])
        #expect(childInfo.constructorSymbols.count == 1)
        let generated = try #require(childInfo.constructorSymbols.first)
        #expect(symbols.parentSymbol(for: generated) == child)
        #expect(symbols.functionSignature(for: generated)?.parameterTypes.count == 1)
        let delegation = try #require(sema.bindings.constructorDelegationCallBinding(for: generated))
        #expect(symbols.parentSymbol(for: delegation.chosenCallee) == parent)
        #expect(symbols.functionSignature(for: delegation.chosenCallee)?.parameterTypes.isEmpty == true)
    }
}
#endif

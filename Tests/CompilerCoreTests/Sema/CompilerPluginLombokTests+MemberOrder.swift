#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CompilerPluginLombokTests {
    @Test
    func lombokMemberOrderRespectsDisabledGettersAndStaticConstructorNames() throws {
        let stubs = """
        package lombok
        enum class AccessLevel { PUBLIC, NONE }
        annotation class Getter(val value: AccessLevel = AccessLevel.PUBLIC)
        annotation class With
        annotation class Data(val staticConstructor: String = "")
        annotation class AllArgsConstructor(val staticName: String = "")
        """
        let source = """
        import lombok.*

        @Data(staticConstructor = "create")
        class Envelope<T> {
            val id: T? = null
            @Getter(AccessLevel.NONE) @With var label: String = ""
        }

        @AllArgsConstructor(staticName = "")
        class EmptyName {
            val code: Int = 1
        }
        """
        let ctx = try semaContext(from: [stubs, source], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let envelope = try #require(ctx.symbol("Envelope"))
        let info = try #require(sema.lombokClasses[envelope])
        let methods = info.methodSymbols.compactMap { symbols.symbol($0) }
        #expect(methods.map { ctx.interner.resolve($0.name) } == [
            "getId", "setLabel", "withLabel", "toString", "equals", "hashCode", "create",
        ])
        let constructor = try #require(info.constructorSymbols.first)
        #expect(symbols.symbol(constructor)?.visibility == .private)
        #expect(symbols.functionSignature(for: constructor)?.parameterTypes.count == 1)
        let factory = try #require(methods.last)
        #expect(factory.visibility == .public)
        #expect(symbols.parentSymbol(for: factory.id) == info.companionSymbol)
        let emptyName = try #require(ctx.symbol("EmptyName"))
        let emptyInfo = try #require(sema.lombokClasses[emptyName])
        let privateConstructor = try #require(emptyInfo.constructorSymbols.first)
        #expect(symbols.symbol(privateConstructor)?.visibility == .private)
        #expect(emptyInfo.methodSymbols.isEmpty)
        #expect(emptyInfo.companionSymbol == nil)
    }
}
#endif

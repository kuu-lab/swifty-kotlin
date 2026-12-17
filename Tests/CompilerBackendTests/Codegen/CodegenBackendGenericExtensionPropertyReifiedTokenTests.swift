#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendGenericExtensionPropertyReifiedTokenTests {
    @Test
    func propertyGetterForwardsBothReifiedTokensIntoItsLambda() throws {
        let source = """
        inline val <reified T> T.kind: (Any) -> Boolean get() = { it is T }
        inline fun <reified U> readKind(value: U): Boolean = value.kind(1)
        """

        let ctx = try loweringContext(from: source, moduleName: "GenericExtensionPropertyReifiedTokens", emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        let property = try #require(sema.symbols.allSymbols().first { symbol in
            symbol.kind == .property
                && ctx.interner.resolve(symbol.name) == "kind"
                && symbol.declSite?.start.file == sourceFile
        })
        let getterSymbol = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property.id))
        let functions = findAllKIRFunctions(in: module)
        let getter = try #require(functions.first { $0.symbol == getterSymbol })
        #expect(getter.params.count == 3)

        let caller = try #require(functions.first { ctx.interner.resolve($0.name) == "readKind" })
        #expect(caller.params.count == 3)
    }
}
#endif

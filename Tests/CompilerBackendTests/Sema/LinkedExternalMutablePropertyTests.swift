@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedExternalMutablePropertyTests {
    private static let declaration = """
        package probe
        import kotlin.internal.KsSymbolName
        public class LinkedCounter @KsSymbolName("kk_atomic_int_create") constructor(initial: Int) {
            @set:KsSymbolName("__kk_atomic_int_store")
            @get:KsSymbolName("__kk_atomic_int_load")
            public external var value: Int
        }
        """

    private static let usage = """
        import probe.LinkedCounter
        fun read(counter: LinkedCounter): Int = counter.value
        fun write(counter: LinkedCounter) { counter.value = 11 }
        fun update(counter: LinkedCounter) { counter.value += 2 }
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path.hasSuffix("/internal/Annotations.kt") })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "/virtual/linked-counter.kt", contents: Data(Self.declaration.utf8), origin: .bundledStdlib)
    }

    @Test
    func sourceOwnsBothExternalAccessorLinks() throws {
        let path = "/virtual/linked-counter-consumer.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try addFixture(to: ctx)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("probe.LinkedCounter.value"))
        #expect(sema.symbols.externalLinkName(for: property) == "__kk_atomic_int_load")
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        #expect(sema.symbols.externalLinkName(for: getter) == "__kk_atomic_int_load")
        #expect(sema.symbols.externalLinkName(for: setter) == "__kk_atomic_int_store")
        #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
        let owner = try #require(ctx.symbol("probe.LinkedCounter"))
        let ownerType = sema.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let getterSignature = try #require(sema.symbols.functionSignature(for: getter))
        let setterSignature = try #require(sema.symbols.functionSignature(for: setter))
        #expect(getterSignature.receiverType == ownerType)
        #expect(getterSignature.parameterTypes.isEmpty)
        #expect(getterSignature.returnType == sema.types.intType)
        #expect(setterSignature.receiverType == ownerType)
        #expect(setterSignature.parameterTypes == [sema.types.intType])
        #expect(setterSignature.returnType == sema.types.unitType)
        #expect(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[property] == nil)
    }
}

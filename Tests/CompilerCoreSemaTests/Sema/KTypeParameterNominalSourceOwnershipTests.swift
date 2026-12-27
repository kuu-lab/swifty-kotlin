@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KTypeParameterNominalSourceOwnershipTests {
    @Test func noStdlibDoesNotInventReflectionTypeParameterNominal() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KTypeParameter"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func declaredInterfaceOwnsReflectionInheritance() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KClassifier
        import kotlin.reflect.KType
        import kotlin.reflect.KTypeParameter
        import kotlin.reflect.KVariance

        fun classifier(parameter: KTypeParameter): KClassifier = parameter
        fun name(parameter: KTypeParameter): String = parameter.name
        fun upperBounds(parameter: KTypeParameter): List<KType> = parameter.upperBounds
        fun variance(parameter: KTypeParameter): KVariance = parameter.variance
        fun reified(parameter: KTypeParameter): Boolean = parameter.isReified
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["reflect/KClassifier.kt", "reflect/KType.kt", "reflect/KAnnotatedElement.kt",
                     "reflect/KTypeParameter.kt", "reflect/KVariance.kt", "reflect/KTypeProjection.kt",
                     "internal/Annotations.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = ["kotlin", "reflect"].map(ctx.interner.intern)
        let fqName = owner + [ctx.interner.intern("KTypeParameter")]
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let parameter = try #require(declarations.first)
        #expect(sema.symbols.symbol(parameter)?.kind == .interface)
        #expect(!sema.symbols.isSyntheticStubSymbol(parameter))
        let file = try #require(sema.symbols.sourceFileID(for: parameter))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let classifier = try #require(sema.symbols.lookup(fqName: owner + [ctx.interner.intern("KClassifier")]))
        #expect(sema.types.isNominalSubtypeSymbol(parameter, of: classifier))
        for name in ["name", "upperBounds", "variance", "isReified"] {
            let property = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(property))
        }
    }
}

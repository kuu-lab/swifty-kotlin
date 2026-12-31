@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KTypeArgumentsSourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI])
    func argumentsKeepsItsProjectionAndRuntimeGetterSlot(target: TargetTriple) throws {
        let path = "ktype-arguments-user.kt"
        let context = try makeCompilationContext(
            inputs: [path],
            bundledStdlibFiles: [
                "kotlin/reflect/KType.kt",
                "kotlin/reflect/KAnnotatedElement.kt",
                "kotlin/reflect/KVariance.kt",
                "kotlin/reflect/KTypeProjection.kt",
                "kotlin/internal/Annotations.kt",
            ],
            moduleName: "KTypeArgumentsSourceOwnership",
            target: target
        )
        let manager = context.sourceManager
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.reflect.KType
        import kotlin.reflect.KTypeProjection

        fun readArguments(value: KType): List<KTypeProjection> = value.arguments
        """.utf8))
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let propertyFQName = ["kotlin", "reflect", "KType", "arguments"].map(context.interner.intern)
        let id = try #require(sema.symbols.lookup(fqName: propertyFQName))
        let property = try #require(sema.symbols.symbol(id))
        let file = try #require(sema.symbols.sourceFileID(for: id))
        #expect(manager.origin(of: file) == .bundledStdlib)
        let record = MetadataEncoder().buildRecord(
            for: property, symbols: sema.symbols, types: sema.types,
            moduleName: "Stdlib", interner: context.interner
        )
        #expect(record.typeSignature == "Lkotlin.collections.List<O<Lkotlin.reflect.KTypeProjection;>>;")
        #expect(record.externalLinkName == nil)
        let roundTrip = MetadataDecoder().decode(MetadataEncoder().serialize([record]))
        #expect(roundTrip.first?.typeSignature == record.typeSignature)

        // RuntimeKTypeBox registers this throwing property getter at slot 0.
        let kir = try #require(context.kir)
        let getters = kir.arena.declarations.flatMap { declaration -> [Int] in
            guard case let .function(function) = declaration,
                  function.name == context.interner.intern("readArguments") else { return [] }
            return function.body.compactMap { instruction in
                guard case let .virtualCall(_, _, _, arguments, _, canThrow, _, .itableDynamic(_, slot)) = instruction,
                      arguments.isEmpty, canThrow else { return nil }
                return slot
            }
        }
        #expect(getters == [0])
    }
}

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

@Suite
struct KTypeParameterSourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI])
    func upperBoundsKeepsItsProjectionAndRuntimeGetterSlot(target: TargetTriple) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm)
        let path = "ktypeparameter-upperbounds-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.reflect.KTypeParameter
        import kotlin.reflect.KType

        fun readUpperBounds(value: KTypeParameter): List<KType> = value.upperBounds
        """.utf8))
        for resource in ["KTypeParameter.kt", "KType.kt", "KAnnotatedElement.kt", "KVariance.kt", "KTypeProjection.kt"] {
            let input = try #require(sources.first { $0.path == "__bundled_kotlin/reflect/\(resource)" })
            _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
        }
        let bridgeAnnotation = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = manager.addFile(path: bridgeAnnotation.path, contents: bridgeAnnotation.contents, origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KTypeParameterSourceOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let propertyFQName = ["kotlin", "reflect", "KTypeParameter", "upperBounds"].map(context.interner.intern)
        let id = try #require(sema.symbols.lookup(fqName: propertyFQName))
        let property = try #require(sema.symbols.symbol(id))
        let file = try #require(sema.symbols.sourceFileID(for: id))
        #expect(manager.origin(of: file) == .bundledStdlib)
        let record = MetadataEncoder().buildRecord(
            for: property, symbols: sema.symbols, types: sema.types,
            moduleName: "Stdlib", interner: context.interner
        )
        #expect(record.typeSignature == "Lkotlin.collections.List<O<Lkotlin.reflect.KType;>>;")
        #expect(record.externalLinkName == nil)
        let roundTrip = MetadataDecoder().decode(MetadataEncoder().serialize([record]))
        #expect(roundTrip.first?.typeSignature == record.typeSignature)

        // RuntimeKTypeParameterBox registers this throwing property getter at slot 2.
        let kir = try #require(context.kir)
        let getters = kir.arena.declarations.flatMap { declaration -> [Int] in
            guard case let .function(function) = declaration,
                  function.name == context.interner.intern("readUpperBounds") else { return [] }
            return function.body.compactMap { instruction in
                guard case let .virtualCall(_, _, _, arguments, _, canThrow, _, .itableDynamic(_, slot)) = instruction,
                      arguments.isEmpty, canThrow else { return nil }
                return slot
            }
        }
        #expect(getters == [2])
    }
}

@Suite
struct KVarianceSourceOwnershipTests {
    @Test func noStdlibDoesNotInventReflectionVarianceEnum() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in ["KVariance", "KTypeProjection"] {
            let fqName = ["kotlin", "reflect", name].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }

    @Test func declaredVarianceOwnsAllEnumEntries() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KVariance

        fun invariant(): KVariance = KVariance.INVARIANT
        fun input(): KVariance = KVariance.IN
        fun output(): KVariance = KVariance.OUT
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/KVariance.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KVariance"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let symbol = try #require(declarations.first)
        #expect(sema.symbols.symbol(symbol)?.kind == .enumClass)
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
        let file = try #require(sema.symbols.sourceFileID(for: symbol))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        for name in ["INVARIANT", "IN", "OUT"] {
            let entry = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(entry))
        }
    }
    @Test func projectionConstructorAndPropertiesAreDeclared() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KType
        import kotlin.reflect.KTypeProjection
        import kotlin.reflect.KVariance

        fun create(type: KType): KTypeProjection = KTypeProjection(variance = KVariance.OUT, type = type)
        fun readVariance(projection: KTypeProjection): KVariance? = projection.variance
        fun readType(projection: KTypeProjection): KType? = projection.type
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["reflect/KType.kt", "reflect/KAnnotatedElement.kt", "reflect/KVariance.kt",
                     "reflect/KTypeProjection.kt", "internal/Annotations.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KTypeProjection"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let projection = try #require(declarations.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(projection))
        let file = try #require(sema.symbols.sourceFileID(for: projection))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let constructor = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern("<init>")]))
        #expect(sema.symbols.externalLinkName(for: constructor) == "__kk_ktypeprojection_create_checked")
    }

}

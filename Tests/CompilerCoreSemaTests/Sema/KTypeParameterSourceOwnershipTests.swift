@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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

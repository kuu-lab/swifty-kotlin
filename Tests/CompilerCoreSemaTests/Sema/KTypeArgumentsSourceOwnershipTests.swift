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

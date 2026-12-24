@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KParameterNameSourceOwnershipTests {
    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI], [false, true])
    func nameUsesLinkedNullablePropertyGetter(target: TargetTriple, bundledSource: Bool) throws {
        let path = "kparameter-name-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.reflect.KParameter

        fun readName(value: KParameter): String? = value.name
        fun readSafeName(value: KParameter?): String? = value?.name
        """.utf8))
        if bundledSource {
            let inputs = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm)
            for file in ["KParameter.kt", "KAnnotatedElement.kt"] {
                let input = try #require(inputs.first { $0.path == "__bundled_kotlin/reflect/\(file)" })
                _ = manager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
            }
        }
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KParameterNameSourceOwnership", inputs: [path], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let id = try #require(sema.symbols.lookup(fqName: ["kotlin", "reflect", "KParameter", "name"].map(context.interner.intern)))
        let property = try #require(sema.symbols.symbol(id))
        let link = "__kk_kparameter_get_name"
        if bundledSource {
            let file = try #require(sema.symbols.sourceFileID(for: id))
            #expect(manager.origin(of: file) == .bundledStdlib)
        } else {
            #expect(property.flags.contains(.synthetic))
        }
        #expect(sema.symbols.propertyType(for: id) == sema.types.makeNullable(sema.types.stringType))
        #expect(sema.symbols.externalLinkName(for: id) == link)
        let record = MetadataEncoder().buildRecord(
            for: property, symbols: sema.symbols, types: sema.types, moduleName: "Stdlib", interner: context.interner
        )
        let imported = try #require(MetadataDecoder().decode(MetadataEncoder().serialize([record])).first)
        #expect(record.typeSignature == "Q<Lkotlin_String;>")
        #expect(imported.typeSignature == record.typeSignature)
        #expect(imported.externalLinkName == link)

        let kir = try #require(context.kir)
        for functionName in ["readName", "readSafeName"] {
            let function = try #require(kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      function.name == context.interner.intern(functionName) else { return nil }
                return function
            }.first)
            let calls = function.body.filter { instruction in
                guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                return symbol == id && callee == context.interner.intern(link) && arguments.count == 1 && !canThrow
            }
            #expect(calls.count == 1)
        }
    }
}

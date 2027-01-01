@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct SingleReceiverNullableStringLengthTests {
    @Test(arguments: ["ordinary", "alias", "ranked", "ambiguous", "hidden", "private", "unimported", "absent"],
          [false, true])
    func ordinaryNullableGetterPrecedesUnsafeMemberOnlyInSingleReceiverTower(
        mode: String, imported: Bool
    ) throws {
        let aliased = mode == "alias"
        let propertyName = aliased ? "renamed" : "length"
        let declarations: String
        if mode == "absent" {
            declarations = "package adapters\nclass Witness\n"
        } else {
            let visibility = mode == "private" ? "private " : ""
            declarations = "package adapters\n\(visibility)val String?.\(propertyName): String get() = \"ordinary\"\n"
                + (mode == "ranked" ? "val Any?.length:Int get()=1\n" : "")
        }
        let extra = "package second\nval String?.length:String get()=\"second\"\n"
        let imports: String = switch mode {
        case "alias": "import adapters.renamed as length"
        case "ambiguous": "import adapters.length\nimport second.length"
        case "private", "unimported", "absent": ""
        default: "import adapters.length"
        }
        let valid = ["ordinary", "alias", "ranked"].contains(mode)
        let body: String
        if valid {
            body = """
                class Other
                fun <T,R> use(x:T, block:T.()->R):R = x.block()
                fun String?.implicit():String = length
                fun explicit(x:String?):String = x.length
                fun active(x:String?):String = use(x) { length }
                fun String.nonnull():Int = length
                """
        } else if mode == "hidden" {
            body = """
                @DslMarker
                @Target(AnnotationTarget.TYPE)
                annotation class Marker
                class Other
                fun <R> outer(x:String?,block:@Marker String?.()->R):R=x.block()
                fun <R> inner(x:Other,block:@Marker Other.()->R):R=x.block()
                fun hidden(x:String?,o:Other):String=outer(x) { inner(o) { length } }
                fun explicit(x:String?):String=outer(x) { this.length }
                """
        } else {
            body = """
                fun String?.implicit():String = length
                fun String.nonnull():Int = length
                """
        }
        let source = "package client\n" + imports + "\n" + body
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("NullableLengthOwners.kklib")
        let providerPath = "/virtual/nullable-length-provider.kt"
        let extraPath = "/virtual/nullable-length-extra.kt"
        let path = "/virtual/nullable-length-client.kt"
        let providerPaths = mode == "ambiguous" ? [providerPath, extraPath] : [providerPath]
        func addProvider(_ ctx: CompilationContext) {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(declarations.utf8))
            if mode == "ambiguous" {
                _ = ctx.sourceManager.addFile(path: extraPath, contents: Data(extra.utf8))
            }
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: providerPaths, moduleName: "NullableLengthOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            addProvider(producer)
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        let inputs = imported ? [path] : providerPaths + [path]
        let searchPaths = imported ? [library.path] : []
        let ctx = if mode == "hidden" {
            try CompilerTestSupport.makeCompilationContext(
                inputs: inputs, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt", "kotlin/DslMarker.kt"],
                searchPaths: searchPaths
            )
        } else {
            CompilerTestSupport.makeCompilationContext(inputs: inputs, searchPaths: searchPaths)
        }
        if !imported { addProvider(ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if valid {
            try CompilerTestSupport.runToKIR(ctx)
        } else {
            try CompilerTestSupport.runSema(ctx)
        }
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let nullable = sema.types.makeNullable(sema.types.stringType)
        let reads = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == path
            else { return nil }
            switch expr {
            case let .nameRef(name, _), let .memberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "length" ? id : nil
            default: return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        if valid {
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try #require(reads.count == 4)
            let properties = sema.symbols.lookupAll(fqName: ["adapters", propertyName].map(ctx.interner.intern))
            let property = try #require(properties.first {
                sema.symbols.extensionPropertyReceiverType(for: $0) == nullable
            })
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.symbol(property)?.flags.contains(.importedLibrary) == imported)
            for index in [0, 1, 2] {
                let read = reads[index]
                #expect(sema.bindings.callBinding(for: read)?.chosenCallee == getter)
                #expect(sema.bindings.callBinding(for: read)?.parameterMapping == [:])
                #expect(sema.bindings.exprType(for: read) == sema.types.stringType)
                if index != 1 {
                    #expect(sema.bindings.identifierSymbol(for: read) == property)
                    #expect(sema.bindings.implicitReceiverMemberReceiverType(for: read) == nullable)
                }
            }
            #expect(sema.bindings.exprType(for: reads[3]) == sema.types.intType)
            #expect(sema.bindings.callBinding(for: reads[3])?.chosenCallee != getter)
            let kir = try #require(ctx.kir)
            let calls = findAllKIRFunctions(in: kir).flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, args, result, _, _, _, _) = instruction,
                      symbol == getter else { return nil }
                #expect(result.flatMap { kir.arena.exprType($0) } == sema.types.stringType)
                return args
            }
            #expect(calls.count == 3)
            #expect(calls.allSatisfy { $0.count == 1 && kir.arena.exprType($0[0]) == nullable })
        } else {
            try #require(reads.count == 2)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code) == [mode == "ambiguous" ? "KSWIFTK-SEMA-0003" : "KSWIFTK-SEMA-0026"])
            #expect(errors.first?.primaryRange == ast.arena.exprRange(reads[0]))
            #expect(sema.bindings.exprType(for: reads[0]) == sema.types.errorType)
            #expect(sema.bindings.identifierSymbol(for: reads[0]) == nil)
            #expect(sema.bindings.callBinding(for: reads[0]) == nil)
            if mode == "hidden" {
                // The type-use marker currently has no tower representation.
                // Preserve rejection of the hidden read and the valid explicit
                // nullable receiver read until marker-aware nested selection.
                let property = try #require(sema.symbols.lookup(fqName: ["adapters", "length"].map(ctx.interner.intern)))
                let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
                #expect(sema.bindings.callBinding(for: reads[1])?.chosenCallee == getter)
                #expect(sema.bindings.exprType(for: reads[1]) == sema.types.stringType)
            } else {
                #expect(sema.bindings.exprType(for: reads[1]) == sema.types.intType)
                #expect(sema.bindings.callBinding(for: reads[1]) == nil)
            }
        }
    }
}

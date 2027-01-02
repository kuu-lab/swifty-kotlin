@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LinkedExternalReadOnlyPropertyStorageTests {
    private let contracts = [
        (owner: "kotlinx.cinterop.CPointer", property: "pointed", link: "kk_cpointer_pointed"),
        (owner: "java.io.File", property: "path", link: "__kk_file_path"),
    ]

    private let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.IntVar
        import java.io.File
        fun pointer(p: CPointer<IntVar>): IntVar = p.pointed
        fun safePointer(p: CPointer<IntVar>?): IntVar? = p?.pointed
        fun pointerReference(): (CPointer<IntVar>) -> IntVar = CPointer<IntVar>::pointed
        fun file(f: File): String = f.path
        fun safeFile(f: File?): String? = f?.path
        fun fileReference(): (File) -> String = File::path
        class Ordinary(val stored: Int) {
            val computed: Int get() = stored
            var withField: Int = 0
                get() = field
                set(value) { field = value }
        }
        """

    private func addFixture(to ctx: CompilationContext, authored: Bool) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let paths = ["__bundled_kotlin/internal/Annotations.kt", "__bundled_java/io/File.kt"]
            + (authored ? ["__bundled_kotlinx/cinterop/CPointer.kt", "__bundled_native/File.kt"] : [])
        for path in paths {
            let source = try #require(sources.first { $0.path == path }, "Missing actual catalog file: \(path)")
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func directSourceAndBareLayout(authored: Bool) throws {
        let path = "/virtual/external-readonly-layout.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        try addFixture(to: ctx, authored: authored)
        try runToKIR(ctx)
        try verify(ctx, authored: authored, imported: false)
    }

    @Test(arguments: [false, true])
    func freshAndLegacyArtifactLayout(authored: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let artifact = directory.appendingPathComponent("LinkedReadonly.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "LinkedReadonly", emit: .library, outputPath: artifact.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
        )
        try addFixture(to: producer, authored: authored)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        var legacyOffsets: [String: Int] = [:]
        for contract in contracts {
            let owner = try #require(producer.symbol(contract.owner))
            let property = try #require(producer.symbol(contract.owner + "." + contract.property))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(sema.symbols.isSourceBackedSymbol(property) == authored)
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
            #expect(sema.symbols.symbol(property)?.flags.contains(.sourceStorageFreeExternalGetter) == authored)
            if authored {
                #expect(layout.fieldOffsets[property] == nil, "Linked source getter has no stored field: \(contract.owner)")
            } else {
                // The legacy synthetic representation is not ordered like
                // the former authored nominal. Compare the actual producer
                // slot, not the old authored-source layout offset.
                legacyOffsets[contract.owner] = try #require(layout.fieldOffsets[property])
            }
        }
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: artifact.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: artifact.appendingPathComponent(metadataPath)))
        for contract in contracts {
            let record = try #require(records.first {
                $0.fqName == contract.owner + "." + contract.property && $0.kind == .property
            })
            let owner = try #require(records.first { $0.fqName == contract.owner && $0.kind == .class })
            #expect(record.externalLinkName == contract.link)
            #expect(record.propertyGetterExternalLinkName == contract.link)
            let field = owner.fieldOffsets?.contains(contract.property + "@") == true
            #expect(field == !authored, "Preserve actual legacy layout; omit source getter field: \(contract.owner)")
            if let offset = legacyOffsets[contract.owner] {
                #expect(owner.fieldOffsets?.contains(contract.property + "@" + String(offset)) == true)
            }
        }
        let path = "/virtual/linked-readonly-consumer.kt"
        let consumer = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: artifact.path, allowDefaultStdlibLibrary: false
        )
        _ = consumer.sourceManager.addFile(path: path, contents: Data(usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, authored: authored, imported: true, legacyOffsets: legacyOffsets)
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        try #require(!consumer.diagnostics.hasError)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for contract in contracts {
            #expect(llvm.split(separator: "\n").contains { $0.contains("call") && $0.contains("@\(contract.link)(") })
        }
    }

    private func verify(
        _ ctx: CompilationContext, authored: Bool, imported: Bool, legacyOffsets: [String: Int] = [:]
    ) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        for contract in contracts {
            let owner = try #require(ctx.symbol(contract.owner))
            let property = try #require(ctx.symbol(contract.owner + "." + contract.property))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            #expect(sema.symbols.isSourceBackedSymbol(property) == (authored || imported))
            #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
            #expect(sema.symbols.externalLinkName(for: property) == contract.link)
            #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
            #expect(sema.symbols.symbol(property)?.flags.contains(.sourceStorageFreeExternalGetter) == (authored && !imported))
            if authored {
                #expect(layout.fieldOffsets[property] == nil, "Source-linked getter must have no instance field")
            } else if imported {
                let expected = try #require(legacyOffsets[contract.owner])
                #expect(layout.fieldOffsets[property] == expected,
                        "Legacy imported owner retains the actual producer field offset")
            }
            let calls = functions.flatMap(\.body).filter {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == contract.link && args.count == 1
            }
            #expect(calls.count >= 3, "Direct/safe/callable-reference runtime link missing: \(contract.link)")
        }
        let ordinary = try #require(ctx.symbol("Ordinary"))
        let stored = try #require(ctx.symbol("Ordinary.stored"))
        let computed = try #require(ctx.symbol("Ordinary.computed"))
        let withField = try #require(ctx.symbol("Ordinary.withField"))
        let layout = try #require(sema.symbols.nominalLayout(for: ordinary))
        let backing = try #require(sema.symbols.backingFieldSymbol(for: withField))
        #expect(layout.fieldOffsets[stored] != nil)
        #expect(layout.fieldOffsets[computed] == nil)
        #expect(layout.fieldOffsets[backing] != nil)
    }
}

@Suite
struct ExplicitStringLengthMemberPrecedenceTests {
    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)], [0, 1, 2])
    func nonnullMemberOwnsDirectAndSafeRead(
        project: (Bool, Bool), stdlibMode: Int
    ) throws {
        try verifyMemberPriority(project: project, stdlibMode: stdlibMode, generic: false)
    }

    @Test(arguments: [(false, false), (false, true), (true, false), (true, true)], [0, 1, 2])
    func nonnullStringBoundOwnsDirectAndSafeRead(
        project: (Bool, Bool), stdlibMode: Int
    ) throws {
        try verifyMemberPriority(project: project, stdlibMode: stdlibMode, generic: true)
    }

    private func verifyMemberPriority(
        project: (Bool, Bool), stdlibMode: Int, generic: Bool
    ) throws {
        let (imported, aliased) = project
        let name = aliased ? "renamed" : "length"
        let declarations = """
            package adapters
            val String?.\(name): String get() = "ordinary"
            """
        let importLine = aliased ? "import adapters.renamed as length" : "import adapters.length"
        let reads = if generic {
            """
            fun <T:String> direct(x:T):Int = x.length
            fun <T:String> safe(x:T?):Int? = x?.length
            fun <T:String?> nullable(x:T):String = x.length
            fun <T:String> aliased(x:T):String = x.extensionLength
            """
        } else {
            """
            fun direct(x:String):Int = x.length
            fun safe(x:String?):Int? = x?.length
            fun nullable(x:String?):String = x.length
            fun aliased(x:String):String = x.extensionLength
            """
        }
        let client = """
            package client
            \(importLine)
            import adapters.\(name) as extensionLength
            \(reads)
            class Other { val length:String = "other" }
            fun other(x:Other):String = x.length
            """
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let catalogPaths = ["kotlin/String.kt", "kswiftk/internal/RuntimePrimitives.kt", "kotlin/CharSequence.kt"]
        let stockArtifact: String?
        let stockGetterLink: String?
        if stdlibMode == 2 {
            let library = directory.appendingPathComponent("ScopedStringStdlib.kklib")
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [], moduleName: "ScopedStringStdlib", emit: .library, outputPath: library.path,
                includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
            )
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for path in catalogPaths {
                let source = try #require(sources.first { $0.path == "__bundled_\(path)" })
                _ = producer.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent("metadata.bin")))
            let canonicalRecord = try #require(records.first { $0.kind == .property && $0.fqName == "kotlin.length" })
            let serializedGetter = try #require(canonicalRecord.propertyGetterExternalLinkName)
            #expect(!serializedGetter.isEmpty)
            stockGetterLink = serializedGetter
            stockArtifact = library.path
        } else {
            stockGetterLink = nil
            stockArtifact = nil
        }
        func check(_ paths: [String], searchPaths: [String] = []) throws {
            let context = if stdlibMode == 1 {
                try CompilerTestSupport.makeCompilationContext(
                    inputs: paths,
                    bundledStdlibFiles: catalogPaths,
                    searchPaths: searchPaths
                )
            } else {
                CompilerTestSupport.makeCompilationContext(inputs: paths, searchPaths: searchPaths,
                    includeStdlib: false, stdlibLibraryPath: stockArtifact, allowDefaultStdlibLibrary: false)
            }
            try runToKIR(context)
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let property = try #require(sema.symbols.lookup(fqName: ["adapters", name].map(context.interner.intern)))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == getter }
            #expect(bindings.count == 2)
            #expect(bindings.keys.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.stringType })
            let canonicalGetterID: SymbolID?
            if stdlibMode != 0 {
                let canonical = try #require(sema.symbols.lookup(fqName: ["kotlin", "length"].map(context.interner.intern)))
                let canonicalGetter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: canonical))
                canonicalGetterID = canonicalGetter
                if stdlibMode == 1 {
                    let file = try #require(sema.symbols.sourceFileID(for: canonical))
                    #expect(context.sourceManager.origin(of: file) == .bundledStdlib)
                } else {
                    let importedCanonical = sema.symbols.isImportedStdlibSymbol(canonical)
                    #expect(importedCanonical)
                    #expect(sema.symbols.accessorOwnerProperty(for: canonicalGetter) == canonical)
                    #expect(sema.symbols.externalLinkName(for: canonicalGetter) == stockGetterLink)
                }
                let selected = sema.bindings.callBindings.filter { $0.value.chosenCallee == canonicalGetter }
                #expect(selected.count == 2)
                #expect(Set(selected.keys.compactMap { sema.bindings.exprType(for: $0) })
                    == Set([sema.types.intType, sema.types.makeNullable(sema.types.intType)]))
                #expect(selected.values.allSatisfy { $0.parameterMapping.isEmpty })
            } else {
                canonicalGetterID = nil
            }
            let kir = try #require(context.kir)
            let functions = findAllKIRFunctions(in: kir)
            for (functionName, type) in [
                ("direct", sema.types.intType),
                ("safe", sema.types.makeNullable(sema.types.intType)),
                ("nullable", sema.types.stringType),
                ("aliased", sema.types.stringType),
                ("other", sema.types.stringType),
            ] {
                let function = try #require(functions.first { context.interner.resolve($0.name) == functionName })
                #expect(function.returnType == type)
                if generic, functionName != "other" {
                    let receiverParameter = try #require(function.params.first)
                    let receiverKind = sema.types.kind(of: receiverParameter.type)
                    if case .typeParam = receiverKind {
                        // The caller's rigid type parameter remains erased at
                        // the KIR boundary; lookup did not substitute String.
                    } else {
                        Issue.record("Expected original type-parameter receiver, found \(receiverKind)")
                    }
                }
                let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                    guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                          symbol == getter else { return nil }
                    return args
                }
                #expect(calls.count == (["nullable", "aliased"].contains(functionName) ? 1 : 0))
                #expect(calls.allSatisfy { $0.count == 1 })
                if let canonicalGetterID, ["direct", "safe"].contains(functionName) {
                    let canonicalCalls = function.body.compactMap { instruction -> [KIRExprID]? in
                        guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                              symbol == canonicalGetterID else { return nil }
                        return args
                    }
                    #expect(canonicalCalls.count == 1)
                    #expect(canonicalCalls.allSatisfy { $0.count == 1 })
                    if generic {
                        let arg = try #require(canonicalCalls.first?.first)
                        let argType = try #require(kir.arena.exprType(arg))
                        let original = try #require(function.params.first?.type)
                        #expect(argType == original)
                    }
                }
            }
        }
        if !imported {
            try withTemporaryFiles(contents: [declarations, client]) { paths in try check(paths) }
            return
        }
        let library = directory.appendingPathComponent("LengthExtension.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                moduleName: "LengthExtension", inputs: [input], outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false
            ))
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: client) { input in
            try check([input], searchPaths: [directory.path])
        }
    }
}

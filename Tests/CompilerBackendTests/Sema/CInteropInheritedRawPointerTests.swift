@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropInheritedRawPointerTests {
    private static let receivers = [
        "UByteVar", "ShortVar", "UShortVar", "IntVar", "UIntVar", "LongVar", "ULongVar", "FloatVar", "DoubleVar",
        "BooleanVarOf<Boolean>", "ByteVarOf<Byte>", "CPointerVarOf<CPointer<IntVar>>",
        "CVariable", "CStructVar", "CEnumVar",
    ]

    private static var usage: String {
        let names = Set(receivers.map { String($0.prefix(while: { $0 != "<" })) })
            .union(["NativePtr", "CPointer"])
        var lines = ["@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)"]
        lines += names.sorted().map { "import kotlinx.cinterop.\($0)" }
        for (index, receiver) in receivers.enumerated() {
            lines += [
                "fun explicit\(index)(v: \(receiver)): NativePtr = v.rawPtr",
                "fun \(receiver).implicit\(index)(): NativePtr = rawPtr",
                "fun safe\(index)(v: \(receiver)?): NativePtr? = v?.rawPtr",
            ]
        }
        lines += [
            "fun reference(): (ShortVar) -> NativePtr = ShortVar::rawPtr",
            "fun <T : CVariable> bounded(v: T): NativePtr = v.rawPtr",
            "fun basePtr(v: CVariable): CPointer<CVariable> = v.ptr",
            "fun structPtr(v: CStructVar): CPointer<CStructVar> = v.ptr",
            "fun enumPtr(v: CEnumVar): CPointer<CEnumVar> = v.ptr",
        ]
        return lines.joined(separator: "\n")
    }

    private func addBundledFixture(to ctx: CompilationContext, authored: Bool = true) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let suffixes = ["/internal/Annotations.kt", "/cinterop/ArenaScopes.kt"] + (authored ? ["/cinterop/CVariable.kt"] : [])
        for suffix in suffixes {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: ["authored", "bare", "user", "wrongLink"])
    func preheaderReservationHasNoSemanticStubWhenSourceOwnsGetter(mode: String) throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if mode != "bare" {
            let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
                $0.path.hasSuffix("/cinterop/CVariable.kt")
            })
            let contents = mode == "wrongLink"
                ? Data(String(decoding: source.contents, as: UTF8.self)
                    .replacingOccurrences(of: "kk_cvar_raw_ptr", with: "kk_cvar_ptr").utf8)
                : source.contents
            _ = ctx.sourceManager.addFile(path: source.path, contents: contents,
                                           origin: mode == "user" ? .user : .bundledStdlib)
        }
        let index: BundledDeclarationIndex
        if mode == "bare" {
            index = .empty
        } else {
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            let ast = try #require(ctx.ast)
            try #require(!ctx.diagnostics.hasError)
            index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        }
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlinx", "cinterop"], symbols: symbols, interner: ctx.interner)
        let owner = phase.ensureClassSymbol(named: "CVariable", in: pkg, symbols: symbols, interner: ctx.interner)
        let nativePointer = phase.ensureClassSymbol(named: "NativePtr", in: pkg, symbols: symbols, interner: ctx.interner)
        let pointerType = types.make(.classType(ClassType(classSymbol: nativePointer, args: [], nullability: .nonNull)))
        let previous = BundledSyntheticStubRegistration.bundledIndex
        defer { BundledSyntheticStubRegistration.bundledIndex = previous }
        BundledSyntheticStubRegistration.bundledIndex = index
        var ids: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerCVariableRawPointerProperty(ownerSymbol: owner, nativePtrType: pointerType,
                                                       symbols: symbols, interner: ctx.interner)
            let properties = symbols.lookupAll(fqName: pkg + [ctx.interner.intern("CVariable"), ctx.interner.intern("rawPtr")])
            try #require(properties.count == 1)
            let property = try #require(properties.first)
            ids.append(property)
            #expect(symbols.parentSymbol(for: property) == owner)
            #expect(symbols.symbol(property)?.flags.contains(.synthetic) == true)
            #expect(symbols.propertyType(for: property) == (mode == "authored" ? nil : pointerType))
            #expect(symbols.externalLinkName(for: property) == (mode == "authored" ? nil : "kk_cvar_raw_ptr"))
        }
        #expect(ids.first == ids.last)
    }

    @Test(arguments: [false, true])
    func bareAndSourceVariableHandlesInheritExactRawPointer(bundled: Bool) throws {
        let path = "/virtual/cinterop-inherited-rawptr.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addBundledFixture(to: ctx) }
        try runToKIR(ctx)
        try verify(ctx, source: bundled, imported: false)
    }

    @Test(arguments: [false, true])
    func partialArtifactUsesInheritedRawPointer(authored: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RawPtr.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "RawPtr", emit: .library, outputPath: library.path,
            includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false
        )
        try addBundledFixture(to: producer, authored: authored)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let producerProperty = try #require(producer.symbol("kotlinx.cinterop.CVariable.rawPtr"))
        #expect(producerSema.symbols.isSourceBackedSymbol(producerProperty) == authored)
        #expect(producerSema.symbols.isSyntheticStubSymbol(producerProperty) == !authored)
        let producerOwner = try #require(producer.symbol("kotlinx.cinterop.CVariable"))
        #expect(producerSema.symbols.nominalLayout(for: producerOwner)?.fieldOffsets[producerProperty] == 2)
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: library.appendingPathComponent("manifest.json"))
        ) as? [String: Any])
        let metadataPath = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadataPath)))
        let propertyRecords = records.filter { $0.fqName == "kotlinx.cinterop.CVariable.rawPtr" && $0.kind == .property }
        #expect(propertyRecords.count == 1)
        let record = try #require(propertyRecords.first)
        #expect(record.externalLinkName == "kk_cvar_raw_ptr")
        #expect(record.propertyGetterExternalLinkName == "kk_cvar_raw_ptr")
        let owner = try #require(records.first { $0.fqName == "kotlinx.cinterop.CVariable" && $0.kind == .class })
        // Keep the historical open-class slot for both legacy and authored
        // representations until inherited layout compatibility is versioned.
        #expect(owner.fieldOffsets?.contains("rawPtr@2") == true)
        let path = "/virtual/cinterop-rawptr-artifact.kt"
        let consumer = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: library.path, allowDefaultStdlibLibrary: false
        )
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, source: authored, imported: true)
        try LoweringPhase().run(consumer)
        let module = try #require(consumer.kir)
        let getter = try #require(findAllKIRFunctions(in: module).first {
            consumer.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_")
        })
        #expect(getter.body.contains { instruction in
            guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
            return consumer.interner.resolve(callee) == "kk_cvar_raw_ptr" && arguments.count == 1 && !canThrow
        })
        try CodegenPhase().run(consumer)
        try #require(!consumer.diagnostics.hasError)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        #expect(llvm.split(separator: "\n").contains {
            $0.contains("call") && $0.contains("@kk_cvar_raw_ptr(")
        })
    }

    private func verify(_ ctx: CompilationContext, source: Bool, imported: Bool) throws {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let ownerPath = ["kotlinx", "cinterop", "CVariable"].map(interner.intern)
        let property = try #require(sema.symbols.lookupAll(fqName: ownerPath + [interner.intern("rawPtr")]).first {
            sema.symbols.symbol($0)?.kind == .property
        })
        let nativePtr = try #require(ctx.symbol("kotlinx.cinterop.NativePtr"))
        let propertyType = try #require(sema.symbols.propertyType(for: property))
        guard case let .classType(nativePtrType) = sema.types.kind(of: propertyType) else {
            Issue.record("Expected NativePtr nominal result")
            return
        }
        #expect(nativePtrType.classSymbol == nativePtr)
        #expect(sema.symbols.externalLinkName(for: property) == "kk_cvar_raw_ptr")
        #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
        #expect(sema.symbols.isSourceBackedSymbol(property) == (source || imported))
        #expect(sema.symbols.isSyntheticStubSymbol(property) == (!source && !imported))
        #expect(sema.symbols.backingFieldSymbol(for: property) == nil)
        let variable = try #require(ctx.symbol("kotlinx.cinterop.CVariable"))
        #expect(sema.symbols.parentSymbol(for: property) == variable)
        #expect(sema.symbols.nominalLayout(for: variable)?.fieldOffsets[property] == 2)
        #expect(sema.symbols.lookupAll(fqName: ownerPath + [interner.intern("rawPtr")]).filter {
            sema.symbols.symbol($0)?.kind == .property
        }.count == 1)

        for (index, receiver) in Self.receivers.enumerated() {
            let ownerName = String(receiver.prefix(while: { $0 != "<" }))
            if ownerName != "CVariable" {
                #expect(sema.symbols.lookupAll(fqName: ["kotlinx", "cinterop", ownerName, "rawPtr"].map(interner.intern))
                    .allSatisfy { sema.symbols.symbol($0)?.kind != .property })
            }
            for spelling in ["explicit", "implicit", "safe"] {
                let function = try #require(findAllKIRFunctions(in: module).first {
                    interner.resolve($0.name) == "\(spelling)\(index)"
                })
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { return false }
                    return symbol == property && interner.resolve(callee) == "kk_cvar_raw_ptr"
                        && arguments.count == 1 && !canThrow
                })
            }
        }
        // Property references use a generated getter wrapper, then the
        // standard function-value adapter. Inspect the actual wrapper ABI
        // rather than expecting the adapter to call rawPtr directly.
        let getter: SymbolID
        if imported {
            getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            #expect(sema.symbols.externalLinkName(for: getter) == "kk_cvar_raw_ptr")
        } else {
            getter = property
        }
        #expect(findAllKIRFunctions(in: module).contains { function in
            interner.resolve(function.name) == (imported ? "kk_lambda_property_getter_\(property.rawValue)" : "get")
                && function.body.contains { instruction in
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else {
                        return false
                    }
                    return symbol == getter && interner.resolve(callee) == "kk_cvar_raw_ptr"
                        && arguments.count == 1 && canThrow == imported
                }
        })
    }
}

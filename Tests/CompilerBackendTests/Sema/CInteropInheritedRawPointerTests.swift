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
        lines.append("fun reference(): (ShortVar) -> NativePtr = ShortVar::rawPtr")
        return lines.joined(separator: "\n")
    }

    private func addBundledFixture(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/ArenaScopes.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    @Test(arguments: [false, true])
    func bareAndSourceVariableHandlesInheritExactRawPointer(bundled: Bool) throws {
        let path = "/virtual/cinterop-inherited-rawptr.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addBundledFixture(to: ctx) }
        try runToKIR(ctx)
        try verify(ctx, imported: false)
    }

    @Test
    func partialArtifactUsesInheritedRawPointer() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("RawPtr.kklib")
        let producer = makeCompilationContext(
            inputs: [], moduleName: "RawPtr", emit: .library, outputPath: library.path,
            includeStdlib: false, stdlibOnly: true
        )
        try addBundledFixture(to: producer)
        try runToLowering(producer)
        try CodegenPhase().run(producer)
        let path = "/virtual/cinterop-rawptr-artifact.kt"
        let consumer = makeCompilationContext(
            inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("consumer.ll").path,
            includeStdlib: false, stdlibLibraryPath: library.path
        )
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        try verify(consumer, imported: true)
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

    private func verify(_ ctx: CompilationContext, imported: Bool) throws {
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

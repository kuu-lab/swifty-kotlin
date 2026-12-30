@testable import CompilerCore
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct OrdinaryCollectionCallbackOwnershipTests {
    private static let extensionSource = """
        package witness
        fun MutableList<Int>.addAll(callback:(Int)->String):String=callback(2)
        """

    private static let calls = """
        fun direct(xs:MutableList<Int>):String=xs.addAll(callback={it.toString()})
        fun trailing(xs:MutableList<Int>):String=xs.addAll { it.toString() }
        fun safe(xs:MutableList<Int>?):String?=xs?.addAll(callback={it.toString()})
        fun typed(xs:MutableList<Int>, f:(Int)->String):String=xs.addAll(callback=f)
        fun safeTyped(xs:MutableList<Int>?, f:(Int)->String):String?=xs?.addAll(callback=f)
        fun value(xs:MutableList<Int>, ys:List<Int>):Boolean=xs.addAll(ys)
        fun safeValue(xs:MutableList<Int>?, ys:List<Int>):Boolean?=xs?.addAll(elements=ys)
        """

    @Test
    func declaredOrdinaryCallbackOwnsItsResultBeforeCollectionValueRecovery() throws {
        let ctx = try kirContext(from: Self.extensionSource + "\n" + Self.calls, includeStdlib: false)
        try checkCalls(ctx)
    }

    @Test
    func importedOrdinaryCallbackOwnsItsResultBeforeCollectionValueRecovery() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("OrdinaryCallback.kklib")
        try withTemporaryFile(contents: Self.extensionSource) { input in
            let options = CompilerOptions(moduleName: "OrdinaryCallback", inputs: [input],
                outputPath: library.path, emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package consumer
            import witness.addAll
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkCalls(ctx)
        }
    }

    private func checkCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let candidate = try #require(sema.symbols.lookupAll(fqName: ["witness", "addAll"].map(ctx.interner.intern))
            .first { sema.symbols.isSourceBackedSymbol($0) })
        let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == candidate }
        #expect(bindings.count == 5)
        #expect(bindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
        #expect(Set(bindings.keys.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
        ])
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for name in ["direct", "trailing", "safe", "typed", "safeTyped"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let selectedCalls = function.body.filter {
                guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
                return symbol == candidate
            }
            #expect(selectedCalls.count == 1, "\(name)")
        }
    }

    @Test
    func actualNominalMemberStillOutranksOrdinaryCallbackExtension() throws {
        let ctx = try semaContext(from: Self.extensionSource + "\n" + """
            abstract class Mine:MutableList<Int> {
                fun addAll(callback:(Int)->String):String=callback(3)
            }
            fun direct(xs:Mine):String=xs.addAll(callback={it.toString()})
            fun safe(xs:Mine?):String?=xs?.addAll { it.toString() }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookupAll(fqName: ["witness", "Mine", "addAll"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == member }.count == 2)
        let lexical = try #require(sema.symbols.lookupAll(fqName: ["witness", "addAll"].map(ctx.interner.intern)).first)
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == lexical })
    }

    @Test
    func wrongLabelDoesNotAuthorizeCollectionValueRecovery() throws {
        let ctx = makeContextFromSource(Self.extensionSource + "\n" + """
            fun wrongLabel(xs:MutableList<Int>)=xs.addAll(wrong={it.toString()})
            """, includeStdlib: false)
        try runSema(ctx)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == ctx.interner.intern("addAll") ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == 1)
        let sema = try #require(ctx.sema)
        for call in calls {
            let range = try #require(ast.arena.exprRange(call))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }
}

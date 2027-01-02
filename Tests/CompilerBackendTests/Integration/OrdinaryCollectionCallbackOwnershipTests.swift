@testable import CompilerCore
import JVMFrontend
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
        let imports = """
            package consumer
            import witness.addAll
            """
        try withTemporaryFile(contents: imports + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkCalls(ctx)
        }
        try withTemporaryFile(contents: imports + "\n" + Self.incompatibleCallbacks) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try checkRejectedCalls(ctx, expectedCount: 2, ordinaryDiagnosticRecovery: true)
            try checkDriverRejects(input, searchPaths: [dir.path])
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

    private static let incompatibleCallbacks = """
        fun wrongInput(xs:MutableList<Int>)=xs.addAll(callback={x:String->x})
        fun wrongArity(xs:MutableList<Int>?)=xs?.addAll(callback={x:Int,y:Int->x.toString()})
        """

    @Test
    func incompatibleOrdinaryCallbackDoesNotAuthorizeCollectionValueRecovery() throws {
        let source = Self.extensionSource + "\n" + Self.incompatibleCallbacks
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        try checkRejectedCalls(ctx, expectedCount: 2, ordinaryDiagnosticRecovery: true)
        try withTemporaryFile(contents: source) { input in
            try checkDriverRejects(input)
        }
    }

    @Test
    func declarationlessValueRecoveryDoesNotAcceptCallableArguments() throws {
        let source = """
            fun invalidRef(value:String):String=value
            fun literal(xs:MutableList<Int>)=xs.addAll { 1 }
            fun reference(xs:MutableList<Int>?)=xs?.addAll(::invalidRef)
            """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        try checkRejectedCalls(ctx, expectedCount: 2)
        try withTemporaryFile(contents: source) { input in
            try checkDriverRejects(input)
        }
    }

    @Test
    func wrongLabelDoesNotAuthorizeCollectionValueRecovery() throws {
        let ctx = makeContextFromSource(Self.extensionSource + "\n" + """
            fun wrongLabel(xs:MutableList<Int>)=xs.addAll(wrong={it.toString()})
            """, includeStdlib: false)
        try runSema(ctx)
        try checkRejectedCalls(ctx, expectedCount: 1)
    }

    private func checkDriverRejects(_ input: String, searchPaths: [String] = []) throws {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kir")
        defer { try? FileManager.default.removeItem(at: output) }
        let options = CompilerOptions(moduleName: "RejectedCallback", inputs: [input],
            outputPath: output.path, emit: .kirDump, searchPaths: searchPaths,
            target: defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false)
        let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
        #expect(result.exitCode != 0)
        #expect(result.diagnostics.contains { $0.severity == .error })
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    private func checkRejectedCalls(
        _ ctx: CompilationContext, expectedCount: Int, ordinaryDiagnosticRecovery: Bool = false
    ) throws {
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == ctx.interner.intern("addAll") ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == expectedCount)
        let sema = try #require(ctx.sema)
        for call in calls {
            let range = try #require(ast.arena.exprRange(call))
            #expect(ctx.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
            if ordinaryDiagnosticRecovery {
                // Sema may retain the ordinary candidate for diagnostics,
                // but must never fabricate the Boolean collection result.
                let binding = try #require(sema.bindings.callBinding(for: call))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.fqName == ["witness", "addAll"].map(ctx.interner.intern))
                let type = try #require(sema.bindings.exprType(for: call))
                #expect([sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
                         sema.types.errorType].contains(type), "actual result: \(sema.types.renderType(type))")
            } else {
                #expect(sema.bindings.callBinding(for: call) == nil)
            }
        }
    }
}

@Suite
struct SequenceIndexPredicateOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: Sequence<Int>, f: (String)->Boolean): Int = xs.indexOfFirst(f)",
        "fun bad(xs: Sequence<Int>, f: (Int)->String): Int = xs.indexOfLast(f)",
        "fun bad(xs: Sequence<Int>): Int = xs.indexOfFirst(42)",
        "fun bad(xs: Sequence<Int>, f: (Int)->Boolean): Int = xs.indexOfLast(wrong=f)",
        "fun bad(xs: Sequence<Int>?, f: (String)->Boolean): Int? = xs?.indexOfFirst(f)",
        "fun bad(xs: Sequence<Int>, f: (Int,Int)->Boolean): Int = xs.indexOfLast(f)",
        "fun bad(xs: Sequence<Int>, f: ((Int)->Boolean)?): Int = xs.indexOfFirst(f)",
    ])
    func malformedRetainedPredicateRequiresDeclaration(source: String) throws {
        try withTemporaryFile(contents: source) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected invalid predicate diagnostic: \(source)")
        }
    }

    @Test
    func validRetainedPredicateWitnessesRemainAvailable() throws {
        let ctx = try semaContext(from: """
            fun test(x: Int): Boolean = x > 0
            fun direct(xs: Sequence<Int>, f: (Int)->Boolean): Int = xs.indexOfFirst(f)
            fun named(xs: Sequence<Int>, f: (Int)->Boolean): Int = xs.indexOfLast(predicate=f)
            fun safe(xs: Sequence<Int>?, f: (Int)->Boolean): Int? = xs?.indexOfFirst(f)
            fun wide(xs: Sequence<Int>, f: (Any)->Boolean): Int = xs.indexOfLast(f)
            fun literal(xs: Sequence<Int>): Int = xs.indexOfFirst { it > 0 }
            fun reference(xs: Sequence<Int>): Int = xs.indexOfLast(::test)
            fun bottom(xs: Sequence<Int>, f: (Int)->Nothing): Int = xs.indexOfFirst(f)
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["indexOfFirst", "indexOfLast"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return names.contains(name) ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == 7)
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) }.filter { $0 == sema.types.intType }.count == 6)
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) }.filter { $0 == sema.types.makeNullable(sema.types.intType) }.count == 1)
    }

    private static let producer = """
        package provider
        fun Sequence<Int>.indexOfFirst(match: (String)->Boolean): String = if (match("x")) "yes" else "no"
        fun Sequence<Int>.indexOfLast(match: (String)->Boolean): String = if (match("x")) "yes" else "no"
        """
    private static let consumer = """
        package consumer
        import provider.indexOfFirst
        import provider.indexOfLast
        fun direct(xs: Sequence<Int>, f: (String)->Boolean): String = xs.indexOfFirst(f)
        fun named(xs: Sequence<Int>, f: (String)->Boolean): String = xs.indexOfLast(match=f)
        fun safe(xs: Sequence<Int>?, f: (String)->Boolean): String? = xs?.indexOfFirst(f)
        """

    @Test
    func ordinarySourcePredicateOverloadsRetainTheirOwnShape() throws {
        let ctx = try semaContext(from: [Self.producer, Self.consumer], includeStdlib: false)
        try checkDeclared(ctx, imported: false)
    }

    @Test
    func ordinaryImportedPredicateOverloadsRetainTheirOwnShape() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("SequenceIndexPredicateProvider.kklib")
        try withTemporaryFile(contents: Self.producer) { input in
            let options = CompilerOptions(moduleName: "SequenceIndexPredicateProvider", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.consumer) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [dir.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkDeclared(ctx, imported: true)
        }
    }

    private func checkDeclared(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let names = Set(["indexOfFirst", "indexOfLast"].map(ctx.interner.intern))
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee).map { names.contains($0.name) } == true
        }
        #expect(calls.count == 3)
        for call in calls {
            let symbol = try #require(sema.symbols.symbol(call.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["provider", ctx.interner.resolve(symbol.name)])
            #expect(symbol.flags.contains(.importedLibrary) == imported)
            #expect(call.parameterMapping == [0: 0])
        }
    }
}

@testable import CompilerCore
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceShuffledArgumentOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(42)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(wrong = 42)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled { 1 }",
        "fun cb(): Int = 1; fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(::cb)",
        "fun bad(xs: Sequence<Int>, values: Array<Int>): Sequence<Int> = xs.shuffled(*values)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(null)",
        """
        package kotlin.random
        abstract class Random
        fun bad(xs: Sequence<Int>, value: Random): Sequence<Int> = xs.shuffled(wrong = value)
        """,
    ])
    func incompatibleBootstrapRandomArgumentsRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func zeroArgumentRouteAndBottomRemainValid() throws {
        let ctx = try kirContext(from: """
            fun zero(xs: Sequence<Int>): Sequence<Int> = xs.shuffled()
            fun bottom(): Nothing = bottom()
            fun fail(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(bottom())
            """, includeStdlib: false)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "zero", in: kir, interner: ctx.interner)
        #expect(body.contains {
            guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_sequence_shuffled" && args.count == 1
        })
    }

    @Test
    func actualNominalRandomTypeRetainsArgumentApplicability() throws {
        // A real user-defined nominal declaration in a bare context, not
        // a claim that the runtime can execute this substitute Random.
        let ctx = try semaContext(from: """
            package kotlin.random
            abstract class Random
            abstract class Derived : Random()
            fun good(xs: Sequence<Int>, value: Random): Sequence<Int> = xs.shuffled(random = value)
            fun derived(xs: Sequence<Int>, value: Derived): Sequence<Int> = xs.shuffled(value)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceAndFreshProjectAlternateOverloadsRemainOrdinary() throws {
        let declarations = """
            package sample
            fun Sequence<Int>.shuffled(other: (Int) -> String): String = other(1)
            fun Sequence<Int>.shuffled(marker: Int): String = marker.toString()
            """
        let calls = """
            fun scalar(xs: Sequence<Int>): String = xs.shuffled(marker = 7)
            fun callback(xs: Sequence<Int>): String = xs.shuffled(other = { it.toString() })
            fun typed(xs: Sequence<Int>, f: (Int) -> String): String = xs.shuffled(other = f)
            fun safe(xs: Sequence<Int>?): String? = xs?.shuffled(marker = 7)
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let name = ctx.interner.intern("shuffled")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                    guard member == name else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(Set(selected).count == 2)
            for symbol in selected {
                #expect(sema.symbols.symbol(symbol)?.fqName == ["sample", "shuffled"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ShuffledProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "ShuffledProject", inputs: [input], outputPath: library.path,
                emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import sample.shuffled
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}

@Suite
struct SequenceElementAtOrElseArgumentOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(\"wrong\", f)",
        "fun bad(xs: Sequence<Int>, f: (String)->Int): Int = xs.elementAtOrElse(0, f)",
        "fun bad(xs: Sequence<Int>, f: (Int)->String): Int = xs.elementAtOrElse(0, f)",
        "fun bad(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(wrong=0, defaultValue=f)",
        "fun bad(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(0, wrong=f)",
        "fun bad(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(0L, f)",
    ])
    func declarationlessInvalidArgumentsReject(source: String) throws {
        try withTemporaryFile(contents: source) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected an ordinary invalid-call diagnostic: \(source)")
        }
    }

    @Test
    func retainedValidOperandsKeepTheirCallShape() throws {
        let ctx = try semaContext(from: """
            fun cb(x: Int): Int = x
            fun direct(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(0, f)
            fun named(xs: Sequence<Int>, f: (Int)->Int): Int = xs.elementAtOrElse(index=0, defaultValue=f)
            fun safe(xs: Sequence<Int>?, f: (Int)->Int): Int? = xs?.elementAtOrElse(0, f)
            fun wide(xs: Sequence<Int>, f: (Any)->Int): Int = xs.elementAtOrElse(0, f)
            fun literal(xs: Sequence<Int>): Int = xs.elementAtOrElse(0) { it }
            fun reference(xs: Sequence<Int>): Int = xs.elementAtOrElse(0, ::cb)
            fun bottom(xs: Sequence<Int>, f: (Int)->Nothing): Int = xs.elementAtOrElse(0, f)
            fun widened(xs: Sequence<Int>, f: (Int)->String): Any = xs.elementAtOrElse(0, f)
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("elementAtOrElse")
        let ids = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            switch expr {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == name ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(ids.count == 8)
        #expect(ids.allSatisfy { sema.bindings.exprType(for: $0) != sema.types.errorType })
    }

    private static let producer = """
        package provider
        fun Sequence<Int>.elementAtOrElse(position: String, fallback: (String)->Int): Int = fallback(position)
        """
    private static let consumer = """
        package consumer
        import provider.elementAtOrElse
        fun direct(xs: Sequence<Int>, f: (String)->Int): Int = xs.elementAtOrElse("x", f)
        fun named(xs: Sequence<Int>, f: (String)->Int): Int = xs.elementAtOrElse(position="x", fallback=f)
        fun safe(xs: Sequence<Int>?, f: (String)->Int): Int? = xs?.elementAtOrElse("x", f)
        """

    @Test
    func ordinaryAlternateSourceOwnsItsArguments() throws {
        let ctx = try semaContext(from: [Self.producer, Self.consumer], includeStdlib: false)
        try checkDeclared(ctx, imported: false)
    }

    @Test
    func ordinaryAlternateFreshArtifactOwnsItsArguments() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let library = dir.appendingPathComponent("ElementAtOrElseProvider.kklib")
        try withTemporaryFile(contents: Self.producer) { input in
            let options = CompilerOptions(moduleName: "ElementAtOrElseProvider", inputs: [input],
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
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("elementAtOrElse")
        }
        #expect(calls.count == 3)
        for call in calls {
            let symbol = try #require(sema.symbols.symbol(call.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["provider", "elementAtOrElse"])
            #expect(symbol.flags.contains(.importedLibrary) == imported)
            #expect(call.parameterMapping == [0: 0, 1: 1])
        }
    }
}


@Suite
struct SequenceScalarExtremaBoundTests {
    @Test(arguments: [
        "fun bad(xs: Sequence<Any>): Any = xs.max()",
        "class Token; fun bad(xs: Sequence<Token>): Token? = xs.minOrNull()",
        "fun bad(xs: Sequence<Int?>): Int? = xs.maxOrNull()",
        "fun bad(xs: Sequence<Any>): Any = xs.min()",
        "fun bad(xs: Sequence<Any>?): Any? = xs?.maxOrNull()",
    ])
    func bootstrapExtremaRequireComparableElements(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func validConcreteAndBoundedElementsRemainApplicable() throws {
        let ctx = try semaContext(from: """
            open class Parent(val n: Int): Comparable<Parent> {
                override fun compareTo(other: Parent): Int = n - other.n
            }
            class Child(n: Int): Parent(n)
            enum class Choice { A, B }
            fun intMax(xs: Sequence<Int>): Int = xs.max()
            fun stringMin(xs: Sequence<String>): String = xs.min()
            fun floatMax(xs: Sequence<Float>): Float? = xs.maxOrNull()
            fun doubleMin(xs: Sequence<Double>): Double? = xs.minOrNull()
            fun self(xs: Sequence<Parent>): Parent = xs.max()
            fun inherited(xs: Sequence<Child>): Child = xs.min()
            fun enumMax(xs: Sequence<Choice>): Choice = xs.max()
            fun <T: Comparable<T>> generic(xs: Sequence<T>): T? = xs.maxOrNull()
            fun projected(xs: Sequence<out Int>): Int = xs.min()
            fun safe(xs: Sequence<Int>?): Int? = xs?.max()
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func ordinaryNonComparableReceiverOverloadRetainsOwnership() throws {
        let declaration = """
            package sample
            class Token
            fun Sequence<Token>.max(): String = "ordinary"
            """
        let calls = """
            fun direct(xs: Sequence<Token>): String = xs.max()
            fun safe(xs: Sequence<Token>?): String? = xs?.max()
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let name = ctx.interner.intern("max")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                    guard member == name else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 2)
            for symbol in selected {
                #expect(sema.symbols.symbol(symbol)?.fqName == ["sample", "max"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declaration + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ExtremaProject.kklib")
        try withTemporaryFile(contents: declaration) { input in
            let options = CompilerOptions(
                moduleName: "ExtremaProject", inputs: [input], outputPath: library.path,
                emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import sample.Token
            import sample.max
            """ + "\n" + calls) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}

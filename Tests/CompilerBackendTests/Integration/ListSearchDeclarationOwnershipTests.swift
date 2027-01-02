@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct ListSearchDeclarationOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: List<Int>): Int = xs.indexOf(1)",
        "fun bad(xs: List<Int>): Int = xs.lastIndexOf(1)",
        "fun bad(xs: List<Int>): Int = xs.indexOf(\"wrong\")",
        "fun bad(xs: List<Int>): Int = xs.lastIndexOf(wrong = 1)",
        "fun bad(xs: MutableList<Int>): Int = xs.indexOf(1)",
        "fun bad(xs: List<Int>?): Int? = xs?.lastIndexOf(element = 1)",
    ])
    func unboundListSearchRequiresADeclaration(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["indexOf", "lastIndexOf"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            switch ast.arena.exprs[index] {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return names.contains(name) ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        try #require(calls.count == 1)
        for id in calls {
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.callableTarget(for: id) == nil)
            #expect(!sema.bindings.isCollectionExpr(id))
            if let type = sema.bindings.exprType(for: id) {
                #expect(sema.types.makeNonNullable(type) != sema.types.intType)
            }
        }
    }

    @Test
    func iterableSequenceAndDeclaredAbstractListSearchKeepExistingRoutes() throws {
        let ctx = try kirContext(from: """
            fun iterable(xs: Iterable<Int>): Int = xs.indexOf(1) + xs.lastIndexOf(2)
            fun sequence(xs: Sequence<Int>): Int = xs.indexOf(1) + xs.lastIndexOf(2)
            class Mine : AbstractList<Int>() {
                override val size: Int get() = 0
                override fun get(index: Int): Int = index
                override fun indexOf(element: Int): Int = 77
                override fun lastIndexOf(element: Int): Int = 88
            }
            fun own(xs: Mine): Int = xs.indexOf(1) + xs.lastIndexOf(2)
            fun base(xs: AbstractList<Int>): Int = xs.indexOf(1) + xs.lastIndexOf(2)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["indexOf", "lastIndexOf"].map(ctx.interner.intern))
        let bound = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.exprs[index], names.contains(name) else { return nil }
            return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
        }
        let own = bound.filter { symbol in
            guard let owner = sema.symbols.parentSymbol(for: symbol) else { return false }
            return sema.symbols.symbol(owner)?.name == ctx.interner.intern("Mine")
        }
        let abstract = bound.filter { symbol in
            guard let owner = sema.symbols.parentSymbol(for: symbol) else { return false }
            return sema.symbols.symbol(owner)?.fqName == ["kotlin", "collections", "AbstractList"].map(ctx.interner.intern)
        }
        #expect(own.count == 2)
        #expect(abstract.count == 2)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for name in ["iterable", "sequence"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            for link in ["kk_sequence_indexOf", "kk_sequence_lastIndexOf"] {
                #expect(body.contains {
                    guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                    return ctx.interner.resolve(callee) == link
                }, "\(name): \(link)")
            }
        }
    }

    @Test
    func actualSourceAndImportedListSearchOverloadsRemainOrdinary() throws {
        let declaration = """
            package search
            fun List<Int>.indexOf(element: Int): Int = element
            fun List<Int>.lastIndexOf(element: Int): Int = element
            fun List<Int>.indexOf(other: String): String = other
            fun List<Int>.lastIndexOf(other: String): String = other
            """
        let calls = """
            fun canonical(xs: List<Int>): Int = xs.indexOf(element = 1) + xs.lastIndexOf(element = 2)
            fun alternate(xs: List<Int>): String = xs.indexOf(other = "x")
            fun safe(xs: List<Int>?): String? = xs?.lastIndexOf(other = "y")
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let names = Set(["indexOf", "lastIndexOf"].map(ctx.interner.intern))
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard names.contains(name) else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(Set(selected).count == 4)
            for symbol in selected {
                let decl = try #require(sema.symbols.symbol(symbol))
                #expect(decl.fqName.first == ctx.interner.intern("search"))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declaration + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ListSearchProject.kklib")
        try withTemporaryFile(contents: declaration) { input in
            let options = CompilerOptions(
                moduleName: "ListSearchProject", inputs: [input], outputPath: library.path,
                emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import search.indexOf
            import search.lastIndexOf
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
struct SequenceSearchBootstrapArgumentShapeTests {
    @Test(arguments: [
        "fun wrong(xs: Sequence<Int>): Int = xs.indexOf(wrong = 1)",
        "fun safeWrong(xs: Sequence<Int>?): Int? = xs?.indexOf(wrong = 1)",
        "fun spread(xs: Sequence<Int>, a: Array<Int>): Int = xs.indexOf(*a)",
        "fun namedSpread(xs: Sequence<Int>, a: Array<Int>): Int = xs.indexOf(element = *a)",
    ])
    func bootstrapSearchRejectsMalformedElementShape(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func normalBootstrapShapeRetainsExistingApplicabilityAndABI() throws {
        let ctx = try kirContext(from: """
            fun named(xs: Sequence<Int>): Int = xs.indexOf(element = 1)
            fun positional(xs: Sequence<Int>): Int = xs.indexOf(1)
            fun safe(xs: Sequence<Int>?): Int? = xs?.indexOf(element = 1)
            fun nullable(xs: Sequence<Int?>): Int = xs.indexOf(null)
            open class Parent
            class Child : Parent()
            fun wider(xs: Sequence<Child>, p: Parent): Int = xs.indexOf(p)
            fun bottom(): Nothing = bottom()
            fun value(xs: Sequence<Int>): Int = xs.indexOf(bottom())
            fun <T> generic(xs: Sequence<T>, value: T): Int = xs.indexOf(element = value)
            """, includeStdlib: false)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for function in ["named", "positional", "safe", "nullable", "wider", "generic"] {
            let body = try findKIRFunctionBody(named: function, in: kir, interner: ctx.interner)
            #expect(body.contains {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "kk_sequence_indexOf" && args.count == 2
            }, "\(function)")
        }
    }

    @Test
    func ordinarySourceAndProjectSearchWithAlternateLabelAndVarargRemainApplicable() throws {
        let declaration = """
            package sample
            fun Sequence<Int>.indexOf(needle: String): String = needle
            fun Sequence<Int>.indexOf(vararg elements: String): String = "vararg"
            """
        let calls = """
            fun alternate(xs: Sequence<Int>): String = xs.indexOf(needle = "x")
            fun safe(xs: Sequence<Int>?): String? = xs?.indexOf(needle = "y")
            fun spread(xs: Sequence<Int>, values: Array<String>): String = xs.indexOf(*values)
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let name = ctx.interner.intern("indexOf")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                    guard member == name else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 3)
            #expect(Set(selected).count == 2)
            for symbol in selected {
                #expect(sema.symbols.symbol(symbol)?.fqName == ["sample", "indexOf"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declaration + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("SearchProject.kklib")
        try withTemporaryFile(contents: declaration) { input in
            let options = CompilerOptions(
                moduleName: "SearchProject", inputs: [input], outputPath: library.path,
                emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import sample.indexOf
            """ + "\n" + calls) { input in
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}

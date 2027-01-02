@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CanonicalMutableListPredicateResolutionTests {
    @Test
    func incompatibleExplicitLambdaInputDoesNotHideApplicableOuterExtension() throws {
        let ctx = try semaContext(from: """
            package witness
            class Box
            fun Box.choose(callback:(Int)->Boolean):Boolean=callback(2)
            fun direct(box:Box):Boolean {
                fun Box.choose(callback:(String)->String):String=callback("x")
                return box.choose { x:Int -> x>0 }
            }
            fun safe(box:Box?):Boolean? {
                fun Box.choose(callback:(String)->String):String=callback("x")
                return box?.choose { x:Int -> x>0 }
            }
            fun nearest(box:Box):String {
                fun Box.choose(callback:(String)->String):String=callback("x")
                return box.choose { x:String -> x }
            }
            fun superAnnotation(box:Box):Boolean {
                fun Box.choose(callback:(Int)->Boolean):Boolean=callback(3)
                return box.choose { x:Number -> x is Int }
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let outer = try #require(sema.symbols.lookupAll(fqName: ["witness", "choose"].map(ctx.interner.intern))
            .first { sema.symbols.symbol($0)?.flags.contains(.localFunction) == false })
        let chosen = sema.bindings.callBindings.filter { $0.value.chosenCallee == outer }
        #expect(chosen.count == 2)
        #expect(Set(chosen.keys.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.booleanType, sema.types.makeNullable(sema.types.booleanType),
        ])
        let local = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("choose")
                && sema.symbols.symbol($0.chosenCallee)?.flags.contains(.localFunction) == true
        }
        #expect(local.count == 2)
    }

    @Test
    func compatibleInputWithWrongBodyResultDoesNotFallThrough() throws {
        let ctx = makeContextFromSource("""
            class Box
            fun Box.choose(callback:(Int)->Boolean):Boolean=callback(2)
            fun bad(box:Box):Boolean {
                fun Box.choose(callback:(Int)->String):String=callback(2)
                return box.choose { x:Int -> x>0 }
            }
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let outer = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("choose")])
            .first { sema.symbols.symbol($0)?.flags.contains(.localFunction) == false })
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == outer })
    }

    private static let incompatible = """
        package adapters
        fun MutableList<Int>.removeAll(other:(String)->String):String=other("x")
        fun MutableList<Int>.retainAll(other:(Int,Int)->String):String=other(1,2)
        """

    private static let calls = """
            fun a(xs:MutableList<Int>):Boolean=xs.removeAll { v:Int -> v>0 }
            fun b(xs:MutableList<Int>):Boolean=xs.retainAll { v -> v>0 }
            fun c(xs:MutableList<Int>?):Boolean?=xs?.removeAll { v:Int -> v>0 }
            fun d(xs:MutableList<Int>?):Boolean?=xs?.retainAll { v -> v>0 }
            fun e(xs:MutableList<Int>):Boolean=xs.removeAll(predicate={ v:Int -> v>0 })
            fun f(xs:MutableList<Int>):Boolean=xs.retainAll(predicate={ v -> v>0 })
            fun g(xs:MutableList<Int>?):Boolean?=xs?.removeAll(predicate={ v:Int -> v>0 })
            fun h(xs:MutableList<Int>?):Boolean?=xs?.retainAll(predicate={ v -> v>0 })
        """
    private static let bundledFiles = [
        "kotlin/IgnorableReturnValue.kt",
        "kotlin/collections/MutableIterator.kt",
        "kotlin/collections/MutableIterable.kt",
    ]

    @Test
    func canonicalPredicateDeclarationOwnsIncompatibleNearerCallback() throws {
        let ctx = try kirContext(from: Self.incompatible + "\n" + Self.calls, bundledStdlibFiles: Self.bundledFiles)
        try checkCanonicalCalls(ctx)
    }

    @Test
    func canonicalPredicateOutranksIncompatibleImportedProjectCallback() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("PredicateProject.kklib")
        try withTemporaryFile(contents: Self.incompatible) { input in
            let options = CompilerOptions(moduleName: "PredicateProject", inputs: [input],
                outputPath: library.path, emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        let imports = """
            package client
            import adapters.removeAll
            import adapters.retainAll
            """
        try withTemporaryFile(contents: imports + "\n" + Self.calls) { input in
            let ctx = try makeCompilationContext(inputs: [input], bundledStdlibFiles: Self.bundledFiles,
                searchPaths: [directory.path])
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkCanonicalCalls(ctx)
        }
        try withTemporaryFile(contents: imports + "\n" + Self.wrongCalls) { input in
            let ctx = try makeCompilationContext(inputs: [input], bundledStdlibFiles: Self.bundledFiles,
                searchPaths: [directory.path])
            try runSema(ctx)
            try checkMalformedCalls(ctx)
        }
    }

    private func checkCanonicalCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for name in ["removeAll", "retainAll"] {
            let canonical = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "collections", name].map(ctx.interner.intern)).first {
                sema.symbols.isSourceBackedSymbol($0)
            })
            let selected = sema.bindings.callBindings.filter { $0.value.chosenCallee == canonical }
            let actualCalls = ast.arena.exprs.enumerated().compactMap { index, expression -> String? in
                let parts: (ExprID, InternedString, SourceRange)
                switch expression {
                case let .memberCall(receiver, callee, _, _, range),
                     let .safeMemberCall(receiver, callee, _, _, range):
                    parts = (receiver, callee, range)
                default:
                    return nil
                }
                guard parts.1 == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: parts.2.start.file) == .user
                else { return nil }
                let id = ExprID(rawValue: Int32(index))
                let receiver = sema.bindings.exprType(for: parts.0).map(sema.types.renderType) ?? "unbound"
                let result = sema.bindings.exprType(for: id).map(sema.types.renderType) ?? "unbound"
                guard let binding = sema.bindings.callBinding(for: id),
                      let symbol = sema.symbols.symbol(binding.chosenCallee)
                else { return "receiver=\(receiver) result=\(result) target=unbound" }
                let signature = sema.symbols.functionSignature(for: symbol.id)
                    .map { $0.parameterTypes.map(sema.types.renderType) } ?? []
                return "receiver=\(receiver) result=\(result) target=\(symbol.fqName.map(ctx.interner.resolve)) params=\(signature)"
            }
            #expect(selected.count == 4, "\(name) actual calls: \(actualCalls)")
            #expect(Set(selected.keys.compactMap { sema.bindings.exprType(for: $0) }) == [
                sema.types.booleanType, sema.types.makeNullable(sema.types.booleanType),
            ])
            #expect(selected.values.allSatisfy { $0.parameterMapping == [0: 0] })
            let calls = findAllKIRFunctions(in: try #require(ctx.kir))
                .filter { ["a", "b", "c", "d", "e", "f", "g", "h"].contains(ctx.interner.resolve($0.name)) }
                .flatMap(\.body)
                .compactMap { instruction -> SymbolID? in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return nil }
                    return symbol
                }
            #expect(calls.filter { $0 == canonical }.count == 4)
            #expect(calls.allSatisfy { symbol in
                sema.symbols.symbol(symbol)?.fqName != ["adapters", name].map(ctx.interner.intern)
            })
        }
    }

    private static let wrongCalls = """
        fun bad(xs:MutableList<Int>)=xs.removeAll(wrong={ v:Int -> v>0 })
        fun safeBad(xs:MutableList<Int>?)=xs?.retainAll(wrong={ v -> v>0 })
        """

    @Test
    func malformedPredicateLabelIsNotErasedByCollectionFallback() throws {
        let ctx = try semaContext(from: Self.incompatible + "\n" + Self.wrongCalls,
            expecting: [.error("KSWIFTK-SEMA-0002", count: 3)], bundledStdlibFiles: Self.bundledFiles)
        try checkMalformedCalls(ctx)
    }

    private func checkMalformedCalls(_ ctx: CompilationContext) throws {
        #expect(ctx.errorDiagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, _, _, args, _), let .safeMemberCall(_, _, _, args, _):
                return args.first?.label == ctx.interner.intern("wrong") ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
        let callFailures = ctx.errorDiagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0002" && $0.message == "No viable overload found for call."
        }
        #expect(callFailures.count == 2)
        for call in calls {
            let range = try #require(ast.arena.exprRange(call))
            #expect(callFailures.contains { $0.primaryRange == range })
        }
    }

    @Test
    func existingOrdinaryAndBareCallbackBehaviorRemainsValid() throws {
        _ = try semaContext(from: """
            package adapters
            fun MutableList<Int>.removeAll(other:(Int)->String):String=other(1)
            fun direct(xs:MutableList<Int>, f:(Int)->String):String=xs.removeAll(other=f)
            fun safe(xs:MutableList<Int>?, f:(Int)->String):String?=xs?.removeAll(other=f)
            fun values(xs:MutableList<Int>, ys:List<Int>):Boolean=xs.removeAll(ys)
            fun barePredicate(xs:MutableList<Int>):Boolean=xs.retainAll { it>0 }
            class Box
            fun <T> Box.generic(callback:(T)->Boolean):Boolean=true
            fun explicit(box:Box):Boolean=box.generic<Int> { x:Int -> x>0 }
            fun explicitSafe(box:Box?):Boolean?=box?.generic<Int> { x:Int -> x>0 }
            """, includeStdlib: false)
    }
}

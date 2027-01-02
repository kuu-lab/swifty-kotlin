@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionBulkMutationArgumentShapeTests {
    @Test(arguments: [
        "fun bad(xs:MutableList<Int>, ys:List<Int>) = xs.removeAll(wrong=ys)",
        "fun bad(xs:MutableList<Int>, ys:List<Int>) = xs.retainAll(wrong=ys)",
        "fun bad(xs:MutableList<Int>, ys:List<Int>) = xs.removeAll(predicate=ys)",
        "fun bad(xs:MutableList<Int>, ys:List<Int>) = xs.retainAll(predicate=ys)",
        "fun bad(xs:MutableList<Int>, zs:Array<List<Int>>) = xs.removeAll(*zs)",
        "fun bad(xs:MutableList<Int>, zs:Array<List<Int>>) = xs.retainAll(*zs)",
        "fun bad(xs:MutableList<Int>?, ys:List<Int>) = xs?.removeAll(wrong=ys)",
        "fun bad(xs:MutableList<Int>?, ys:List<Int>) = xs?.retainAll(wrong=ys)",
    ])
    func malformedValueArgumentsCannotBindBulkMutationFallback(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }

    @Test
    func validNamedPositionalAndSafeCallsKeepTheDeclaredValueMapping() throws {
        let context = try loweringContext(from: """
            fun namedRemove(xs: MutableList<Int>, ys: List<Int>): Boolean = xs.removeAll(elements = ys)
            fun namedRetain(xs: MutableList<Int>, ys: List<Int>): Boolean = xs.retainAll(elements = ys)
            fun positionalRemove(xs: MutableList<Int>, ys: List<Int>): Boolean = xs.removeAll(ys)
            fun positionalRetain(xs: MutableList<Int>, ys: List<Int>): Boolean = xs.retainAll(ys)
            fun safeRemove(xs: MutableList<Int>?, ys: List<Int>): Boolean? = xs?.removeAll(elements = ys)
            fun safeRetain(xs: MutableList<Int>?, ys: List<Int>): Boolean? = xs?.retainAll(elements = ys)
            fun ordinaryRemove(xs: MutableCollection<Int>, ys: List<Int>): Boolean = xs.removeAll(elements = ys)
            fun ordinaryRetain(xs: MutableCollection<Int>, ys: List<Int>): Boolean = xs.retainAll(elements = ys)
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        for (function, link) in [
            ("namedRemove", "__kk_mutable_collection_removeAll_throwing"),
            ("namedRetain", "__kk_mutable_collection_retainAll_throwing"),
            ("positionalRemove", "__kk_mutable_collection_removeAll_throwing"),
            ("positionalRetain", "__kk_mutable_collection_retainAll_throwing"),
            ("safeRemove", "__kk_mutable_collection_removeAll_throwing"),
            ("safeRetain", "__kk_mutable_collection_retainAll_throwing"),
            ("ordinaryRemove", "__kk_mutable_collection_removeAll_throwing"),
            ("ordinaryRetain", "__kk_mutable_collection_retainAll_throwing"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: kir, interner: context.interner)
            let chosen = try #require(body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction,
                      context.interner.resolve(callee) == link else { return nil }
                #expect(args.count == 2 && canThrow, "\(function)")
                return symbol
            }.first)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.parameterTypes.count == 1)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
                == [context.interner.intern("elements")])
            #expect(sema.bindings.callBindings.values.contains {
                $0.chosenCallee == chosen && $0.parameterMapping == [0: 0]
            })
        }
        // Existing bare predicate syntax uses its separate contextual path.
        // This test only preserves applicability; predicate ABI is not changed.
        _ = try semaContext(from: """
            fun predicateRemove(xs: MutableList<Int>): Boolean = xs.removeAll(predicate = { v -> v > 0 })
            fun predicateRetain(xs: MutableList<Int>): Boolean = xs.retainAll { v -> v > 0 }
            """, includeStdlib: false)
    }

    @Test(arguments: [
        ("fun unsupported(xs:MutableList<Int>, f:(Int)->Boolean) = xs.removeAll(predicate=f)", "KSWIFTK-SEMA-0002"),
        ("fun unsupported(xs:MutableList<Int>, f:(Int)->Boolean) = xs.retainAll(predicate=f)", "KSWIFTK-SEMA-0002"),
        ("fun unsupported(xs:MutableList<Int>, f:(Int)->Boolean) = xs.removeAll(f)", "KSWIFTK-SEMA-0473"),
        ("fun unsupported(xs:MutableList<Int>, f:(Int)->Boolean) = xs.retainAll(f)", "KSWIFTK-SEMA-0473"),
        ("fun unsupported(xs:MutableList<Int>?, f:(Int)->Boolean) = xs?.removeAll(predicate=f)", "KSWIFTK-SEMA-0002"),
        ("fun unsupported(xs:MutableList<Int>?, f:(Int)->Boolean) = xs?.retainAll(predicate=f)", "KSWIFTK-SEMA-0002"),
        ("fun unsupported(xs:MutableList<Int>?, f:(Int)->Boolean) = xs?.removeAll(f)", "KSWIFTK-SEMA-0473"),
        ("fun unsupported(xs:MutableList<Int>?, f:(Int)->Boolean) = xs?.retainAll(f)", "KSWIFTK-SEMA-0473"),
    ])
    func bareTypedPredicatesStillRequireOrdinaryDeclarations(source: String, diagnostic: String) throws {
        _ = try semaContext(from: source, expecting: [.error(diagnostic)], includeStdlib: false)
    }

    @Test
    func ordinaryLexicalAlternativesKeepTheirOwnLabelsInSourceAndProject() throws {
        let declarations = """
        package adapters
        fun MutableList<Int>.removeAll(other: String): String = other
        fun MutableList<Int>.retainAll(other: String): String = other
        fun MutableList<Int>.removeAll(predicate: (Int) -> Boolean): Boolean = predicate(1)
        fun MutableList<Int>.retainAll(predicate: (Int) -> Boolean): Boolean = predicate(1)
        """
        let calls = """
        fun remove(xs: MutableList<Int>): String = xs.removeAll(other = "ordinary")
        fun retain(xs: MutableList<Int>): String = xs.retainAll(other = "ordinary")
        fun safeRemove(xs: MutableList<Int>?): String? = xs?.removeAll(other = "ordinary")
        fun safeRetain(xs: MutableList<Int>?): String? = xs?.retainAll(other = "ordinary")
        fun removeNamedPredicate(xs: MutableList<Int>, f: (Int) -> Boolean): Boolean = xs.removeAll(predicate = f)
        fun retainNamedPredicate(xs: MutableList<Int>, f: (Int) -> Boolean): Boolean = xs.retainAll(predicate = f)
        fun removePredicate(xs: MutableList<Int>, f: (Int) -> Boolean): Boolean = xs.removeAll(f)
        fun retainPredicate(xs: MutableList<Int>, f: (Int) -> Boolean): Boolean = xs.retainAll(f)
        fun safeRemoveNamedPredicate(xs: MutableList<Int>?, f: (Int) -> Boolean): Boolean? = xs?.removeAll(predicate = f)
        fun safeRetainNamedPredicate(xs: MutableList<Int>?, f: (Int) -> Boolean): Boolean? = xs?.retainAll(predicate = f)
        fun safeRemovePredicate(xs: MutableList<Int>?, f: (Int) -> Boolean): Boolean? = xs?.removeAll(f)
        fun safeRetainPredicate(xs: MutableList<Int>?, f: (Int) -> Boolean): Boolean? = xs?.retainAll(f)
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let interner = context.interner
            for name in ["removeAll", "retainAll"] {
                let overloads = sema.symbols.lookupAll(fqName: ["adapters", name].map(interner.intern))
                let symbol = try #require(overloads.first {
                    sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.stringType]
                })
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == symbol }
                #expect(bindings.count == 2, "\(name)")
                #expect(bindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
                #expect(Set(bindings.keys.compactMap { sema.bindings.exprType(for: $0) }) == Set([
                    sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
                ]))
                let predicate = try #require(overloads.first { candidate in
                    guard let signature = sema.symbols.functionSignature(for: candidate),
                          let parameter = signature.parameterTypes.first,
                          case .functionType = sema.types.kind(of: parameter) else { return false }
                    return signature.returnType == sema.types.booleanType
                })
                #expect(sema.symbols.isSourceBackedSymbol(predicate))
                let predicateBindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == predicate }
                #expect(predicateBindings.count == 4, "\(name) typed predicate")
                #expect(predicateBindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
                #expect(Set(predicateBindings.keys.compactMap { sema.bindings.exprType(for: $0) }) == Set([
                    sema.types.booleanType, sema.types.makeNullable(sema.types.booleanType),
                ]))
            }
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("BulkShapeProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(moduleName: "BulkShapeProject", inputs: [input],
                outputPath: library.path, emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import adapters.removeAll
            import adapters.retainAll
            """ + "\n" + calls) { input in
            let context = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}

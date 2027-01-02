@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionContainsAllArgumentShapeTests {
    @Test(arguments: [
        ("fun bad(xs:List<Int>, ys:List<Int>)=xs.containsAll(wrong=ys)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:Collection<Int>, ys:List<Int>)=xs.containsAll(wrong=ys)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:MutableCollection<Int>, ys:List<Int>)=xs.containsAll(wrong=ys)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:List<Int>?, ys:List<Int>)=xs?.containsAll(wrong=ys)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:List<Int>, zs:Array<List<Int>>)=xs.containsAll(*zs)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:Collection<Int>, zs:Array<List<Int>>)=xs.containsAll(*zs)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:MutableCollection<Int>, zs:Array<List<Int>>)=xs.containsAll(*zs)", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:List<Int>)=xs.containsAll(predicate={ v:Int -> v>0 })", "KSWIFTK-SEMA-0002"),
        ("fun bad(xs:Collection<Int>)=xs.containsAll { v:Int -> v>0 }", "KSWIFTK-SEMA-0473"),
        ("fun bad(xs:MutableCollection<Int>)=xs.containsAll { v:Int -> v>0 }", "KSWIFTK-SEMA-0473"),
        ("fun bad(xs:List<Int>?)=xs?.containsAll(predicate={ v:Int -> v>0 })", "KSWIFTK-SEMA-0002"),
        ("fun predicate(v:Int):Boolean=v>0\nfun bad(xs:List<Int>)=xs.containsAll(::predicate)", "KSWIFTK-SEMA-0473"),
    ])
    func malformedArgumentShapesCannotBindRetainedContainsAll(source: String, diagnostic: String) throws {
        _ = try semaContext(from: source, expecting: [.error(diagnostic)], includeStdlib: false)
    }

    @Test
    func ordinaryNamedParameterMetadataAndCheckedCarrierArePreserved() throws {
        let context = try loweringContext(from: """
            fun list(xs:List<Int>,ys:List<Int>):Boolean=xs.containsAll(elements=ys)
            fun collection(xs:Collection<Int>,ys:List<Int>):Boolean=xs.containsAll(elements=ys)
            fun mutable(xs:MutableCollection<Int>,ys:List<Int>):Boolean=xs.containsAll(elements=ys)
            fun safe(xs:List<Int>?,ys:List<Int>):Boolean?=xs?.containsAll(elements=ys)
            fun position(xs:List<Int>,ys:List<Int>):Boolean=xs.containsAll(ys)
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let interner = context.interner
        let declared = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection", "containsAll"].map(interner.intern)))
        let signature = try #require(sema.symbols.functionSignature(for: declared))
        #expect(signature.parameterTypes.count == 1)
        let parameter = try #require(signature.valueParameterSymbols.first)
        #expect(sema.symbols.symbol(parameter)?.name == interner.intern("elements"))
        #expect(sema.symbols.parentSymbol(for: parameter) == declared)
        #expect(signature.valueParameterHasDefaultValues == [false])
        #expect(signature.valueParameterIsVararg == [false])
        for name in ["list", "collection", "mutable", "safe", "position"] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: interner)
            #expect(body.filter { instruction in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                return symbol == declared && interner.resolve(callee) == "__kk_collection_containsAll_checked"
                    && args.count == 2 && canThrow
            }.count == 1, "\(name)")
        }
        #expect(sema.bindings.callBindings.values.filter {
            $0.chosenCallee == declared && $0.parameterMapping == [0: 0]
        }.count == 5)
    }

    @Test
    func ordinarySourceAndImportedAlternativesRemainApplicable() throws {
        let declarations = """
        package adapters
        fun List<Int>.containsAll(other:String):String=other
        fun List<Int>.containsAll(predicate:(Int)->Boolean):Boolean=predicate(1)
        """
        let calls = """
        fun direct(xs:List<Int>):String=xs.containsAll(other="ordinary")
        fun safe(xs:List<Int>?):String?=xs?.containsAll(other="ordinary")
        fun predicate(xs:List<Int>):Boolean=xs.containsAll(predicate={ v -> v>0 })
        fun typed(xs:List<Int>, f:(Int)->Boolean):Boolean=xs.containsAll(predicate=f)
        fun safePredicate(xs:List<Int>?):Boolean?=xs?.containsAll(predicate={ v -> v>0 })
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let interner = context.interner
            let overloads = sema.symbols.lookupAll(fqName: ["adapters", "containsAll"].map(interner.intern))
            let value = try #require(overloads.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.stringType]
            })
            let predicate = try #require(overloads.first { candidate in
                guard let sig = sema.symbols.functionSignature(for: candidate),
                      let parameter = sig.parameterTypes.first,
                      case .functionType = sema.types.kind(of: parameter) else { return false }
                return sig.returnType == sema.types.booleanType
            })
            for (symbol, count, result) in [(value, 2, sema.types.stringType), (predicate, 3, sema.types.booleanType)] {
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
                let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == symbol }
                #expect(bindings.count == count)
                #expect(bindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
                #expect(Set(bindings.keys.compactMap { sema.bindings.exprType(for: $0) }) == Set([
                    result, sema.types.makeNullable(result),
                ]))
            }
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ContainsAllProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(moduleName: "ContainsAllProject", inputs: [input],
                outputPath: library.path, emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import adapters.containsAll
            """ + "\n" + calls) { input in
            let context = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}

@Suite
struct CollectionContainsElementArgumentShapeTests {
    @Test(arguments: [
        "fun direct(xs:List<Int>):Boolean=xs.contains(wrong=1)",
        "fun safe(xs:List<Int>?):Boolean?=xs?.contains(wrong=1)",
        "fun List<Int>.implicit():Boolean=contains(wrong=1)",
    ])
    func wrongLabelsStillReject(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }

    @Test
    func canonicalNamedAndLexicalCallsUseOrdinaryParameters() throws {
        let context = try semaContext(from: """
            fun direct(xs:List<Int>):Boolean=xs.contains(element=1)
            fun safe(xs:List<Int>?):Boolean?=xs?.contains(element=1)
            fun List<Int>.implicit():Boolean=contains(element=1)
            fun List<Int>.positional():Boolean=contains(1)
            fun lexical(xs:List<Int>):String {
                fun List<Int>.contains(marker:String):String=marker
                return xs.contains(marker="own")
            }
            fun List<Int>.lexicalImplicit():String {
                fun List<Int>.contains(marker:String):String=marker
                return contains(marker="own")
            }
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let declared = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "Collection", "contains"].map(interner.intern)))
        let signature = try #require(sema.symbols.functionSignature(for: declared))
        let parameter = try #require(signature.valueParameterSymbols.first)
        #expect(sema.symbols.symbol(parameter)?.name == interner.intern("element"))
        #expect(sema.symbols.parentSymbol(for: parameter) == declared)
        #expect(signature.valueParameterHasDefaultValues == [false])
        #expect(signature.valueParameterIsVararg == [false])
        let bindings = sema.bindings.callBindings.values
        #expect(bindings.filter { $0.chosenCallee == declared && $0.parameterMapping == [0: 0] }.count == 4)
        let lexical = bindings.filter { binding in
            guard let target = sema.symbols.symbol(binding.chosenCallee),
                  target.name == interner.intern("contains"),
                  let sig = sema.symbols.functionSignature(for: target.id) else { return false }
            return sema.symbols.isSourceBackedSymbol(target.id)
                && sig.parameterTypes == [sema.types.stringType]
                && sig.returnType == sema.types.stringType
                && binding.parameterMapping == [0: 0]
        }
        #expect(lexical.count == 2)
    }

    @Test
    func ordinaryProjectAlternateRetainsItsOwnLabel() throws {
        let declaration = """
        package adapters
        fun List<Int>.contains(marker:String):String=marker
        """
        let calls = """
        fun direct(xs:List<Int>):String=xs.contains(marker="own")
        fun safe(xs:List<Int>?):String?=xs?.contains(marker="own")
        fun List<Int>.implicit():String=contains(marker="own")
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let target = try #require(sema.symbols.lookup(fqName: ["adapters", "contains"].map(context.interner.intern)))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.bindings.callBindings.values.filter {
                $0.chosenCallee == target && $0.parameterMapping == [0: 0]
            }.count == 3)
        }
        try check(semaContext(from: declaration + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ContainsProject.kklib")
        try withTemporaryFile(contents: declaration) { input in
            let options = CompilerOptions(moduleName: "ContainsProject", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: "package client\nimport adapters.contains\n" + calls) { input in
            let context = CompilerTestSupport.makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try check(context)
        }
    }
}

@Suite
struct ImplicitContainsVisibilityTests {
    private static let provider = """
        package authored
        class Secret {
            private fun contains(value:Int): Int = value
            fun visibleInside(): Int = contains(1)
        }
        open class ProtectedOwner {
            protected fun contains(value:Int): Int = value
            fun visibleInside(): Int = contains(1)
        }
        class Derived: ProtectedOwner() { fun accessible():Int=contains(1) }
        """

    private static let visible = """
        package consumer
        import authored.*
        fun Secret.contains(value:Int):String="extension"
        fun ProtectedOwner.contains(value:Int):String="extension"
        fun Secret.visible(): String = contains(1)
        fun ProtectedOwner.visible(): String = contains(1)
        """

    private static let invisible = """
        package consumer
        import authored.*
        fun Secret.invalid(): Int = contains(1)
        fun ProtectedOwner.invalid(): Int = contains(1)
        """

    @Test
    func sourceImplicitContainsRespectsOrdinaryVisibility() throws {
        try withTemporaryFile(contents: Self.provider) { provider in
            try withTemporaryFile(contents: Self.visible) { consumer in
                let context = makeCompilationContext(inputs: [provider, consumer], includeStdlib: false)
                try runSema(context)
                try checkVisible(context, consumer: consumer)
                let inside = try containsCalls(context, path: provider)
                try #require(inside.count == 3)
                let sema = try #require(context.sema)
                let targets = try inside.map { id in
                    let binding = try #require(sema.bindings.callBinding(for: id))
                    return try #require(sema.symbols.symbol(binding.chosenCallee))
                }
                #expect(targets.filter { $0.visibility == .private }.count == 1)
                #expect(targets.filter { $0.visibility == .protected }.count == 2)
                #expect(inside.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.intType })
            }
            try withTemporaryFile(contents: Self.invisible) { consumer in
                let context = makeCompilationContext(inputs: [provider, consumer], includeStdlib: false)
                try runSema(context)
                try checkInvisible(context, consumer: consumer)
            }
        }
    }

    @Test
    func freshProjectImplicitContainsRespectsOrdinaryVisibility() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ContainsVisibility.kklib")
        try withTemporaryFile(contents: Self.provider) { provider in
            let options = CompilerOptions(moduleName: "ContainsVisibility", inputs: [provider],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: Self.visible) { consumer in
            let context = makeCompilationContext(inputs: [consumer], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try checkVisible(context, consumer: consumer)
        }
        try withTemporaryFile(contents: Self.invisible) { consumer in
            let context = makeCompilationContext(inputs: [consumer], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            try checkInvisible(context, consumer: consumer)
        }
    }

    private func containsCalls(_ context: CompilationContext, path: String) throws -> [ExprID] {
        let ast = try #require(context.ast)
        let name = context.interner.intern("contains")
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == name, context.sourceManager.path(of: range.start.file) == path
            else { return nil }
            return id
        }
    }

    private func checkVisible(_ context: CompilationContext, consumer: String) throws {
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let calls = try containsCalls(context, path: consumer)
        try #require(calls.count == 2)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(target.fqName.map(context.interner.resolve) == ["consumer", "contains"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
        }
    }

    private func checkInvisible(_ context: CompilationContext, consumer: String) throws {
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let calls = try containsCalls(context, path: consumer)
        try #require(calls.count == 2)
        for id in calls {
            let range = try #require(ast.arena.exprRange(id))
            #expect(context.errorDiagnostics.contains { $0.primaryRange.map(range.contains) == true })
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
        }
    }
}

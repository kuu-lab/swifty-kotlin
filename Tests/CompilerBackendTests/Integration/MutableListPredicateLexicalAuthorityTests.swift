@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableListPredicateLexicalAuthorityTests {
    @Test
    func declaredPredicatesOwnContextualLambdaAndCallableReferenceInSourceAndProject() throws {
        let declarations = """
        package adapters
        fun MutableList<Int>.removeAll(other:(Int)->String): String = other(1)
        fun MutableList<Int>.retainAll(other:(Int)->String): String = other(2)
        """
        let calls = """
        fun direct(xs:MutableList<Int>):String=xs.removeAll(other={it.toString()})
        fun safe(xs:MutableList<Int>?):String?=xs?.removeAll(other={it.toString()})
        fun retain(xs:MutableList<Int>):String=xs.retainAll(other={it.toString()})
        fun safeRetain(xs:MutableList<Int>?):String?=xs?.retainAll(other={it.toString()})
        fun trailing(xs:MutableList<Int>):String=xs.removeAll { it.toString() }
        fun trailingRetain(xs:MutableList<Int>):String=xs.retainAll { it.toString() }
        fun text(v:Int):String=v.toString()
        fun reference(xs:MutableList<Int>):String=xs.removeAll(other=::text)
        fun safeReference(xs:MutableList<Int>?):String?=xs?.retainAll(other=::text)
        fun typed(xs:MutableList<Int>, f:(Int)->String):String=xs.removeAll(other=f)
        fun typedSafe(xs:MutableList<Int>?, f:(Int)->String):String?=xs?.retainAll(other=f)
        """
        func check(_ context: CompilationContext) throws {
            try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let sema = try #require(context.sema)
            let interner = context.interner
            for name in ["removeAll", "retainAll"] {
                let chosen = try #require(sema.symbols.lookup(fqName: ["adapters", name].map(interner.intern)))
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == chosen }
                #expect(bindings.count == 5, "\(name)")
                #expect(bindings.values.allSatisfy { $0.parameterMapping == [0: 0] })
                #expect(Set(bindings.keys.compactMap { sema.bindings.exprType(for: $0) }) == Set([
                    sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
                ]))
            }
        }
        try check(semaContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("PredicateProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(moduleName: "PredicateProject", inputs: [input],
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

    @Test
    func declaredPredicateDoesNotAuthorizeWrongLabelRecovery() throws {
        _ = try semaContext(from: """
            package adapters
            fun MutableList<Int>.removeAll(other:(Int)->String):String=other(1)
            fun MutableList<Int>.retainAll(other:(Int)->String):String=other(2)
            fun bad(xs:MutableList<Int>)=xs.removeAll(wrong={it>0})
            fun safeBad(xs:MutableList<Int>?)=xs?.retainAll(wrong={it>0})
            """, expecting: [.error("KSWIFTK-SEMA-0002", count: 2)], includeStdlib: false)
    }

    @Test
    func bareValueAndPredicateCompatibilityKeepExistingApplicability() throws {
        _ = try semaContext(from: """
            fun valueRemove(xs:MutableList<Int>, ys:List<Int>):Boolean=xs.removeAll(elements=ys)
            fun valueRetain(xs:MutableList<Int>, ys:List<Int>):Boolean=xs.retainAll(ys)
            fun safeValue(xs:MutableList<Int>?, ys:List<Int>):Boolean?=xs?.removeAll(elements=ys)
            fun predicateRemove(xs:MutableList<Int>):Boolean=xs.removeAll(predicate={it>0})
            fun predicateRetain(xs:MutableList<Int>):Boolean=xs.retainAll { it>0 }
            """, includeStdlib: false)
    }

    @Test
    func inapplicableCallbackShapePreservesCanonicalPredicateApplicability() throws {
        let incompatible = """
            package adapters
            fun MutableList<Int>.removeAll(other:(String)->String):String=other("x")
            fun MutableList<Int>.retainAll(other:(Int,Int)->String):String=other(1,2)
            """
        let calls = """
            fun a(xs:MutableList<Int>):Boolean=xs.removeAll { v:Int -> v>0 }
            fun b(xs:MutableList<Int>):Boolean=xs.retainAll { v -> v>0 }
            fun c(xs:MutableList<Int>?):Boolean?=xs?.removeAll { v:Int -> v>0 }
            fun d(xs:MutableList<Int>?):Boolean?=xs?.retainAll { v -> v>0 }
            """
        // The pre-existing bare recovery accepts these calls but has no
        // canonical predicate declaration. Protect that prior diagnostic
        // behavior without claiming that its recorded call target is correct.
        _ = try semaContext(from: incompatible + "\n" + calls, includeStdlib: false)
        let sourceFiles = [
            "kotlin/IgnorableReturnValue.kt",
            "kotlin/collections/MutableIterator.kt",
            "kotlin/collections/MutableIterable.kt",
        ]
        // A real scoped predicate declaration must retain prior applicability
        // when the nearer callback fails its explicit input annotation/arity.
        _ = try semaContext(from: incompatible + "\n" + calls, bundledStdlibFiles: sourceFiles)
        let namedCalls = """
            fun a(xs:MutableList<Int>):Boolean=xs.removeAll(predicate={ v:Int -> v>0 })
            fun b(xs:MutableList<Int>):Boolean=xs.retainAll(predicate={ v -> v>0 })
            fun c(xs:MutableList<Int>?):Boolean?=xs?.removeAll(predicate={ v:Int -> v>0 })
            fun d(xs:MutableList<Int>?):Boolean?=xs?.retainAll(predicate={ v -> v>0 })
            """
        // Both named and positional calls retain applicability with the
        // genuine scoped predicate source. The separate pre-existing
        // canonical target-selection mismatch is not asserted fixed here.
        _ = try semaContext(from: incompatible + "\n" + namedCalls, bundledStdlibFiles: sourceFiles)
    }

    @Test
    func unrelatedReceiverDeclarationCannotBecomeApplicable() throws {
        // A same-named extension on an unrelated receiver must not be used
        // to contextualize the mutable list's callback.
        let context = try semaContext(from: """
            package adapters
            class Other
            fun Other.removeAll(other:(Int)->String):String=other(1)
            fun list(xs:MutableList<Int>):Boolean=xs.removeAll { it>0 }
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let unrelated = try #require(sema.symbols.lookup(fqName: ["adapters", "removeAll"].map(context.interner.intern)))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == unrelated })
    }
}

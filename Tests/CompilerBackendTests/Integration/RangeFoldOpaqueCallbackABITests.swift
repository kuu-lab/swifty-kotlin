@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFoldOpaqueCallbackABITests {
    @Test
    func retainedRangeFoldSplitsOpaqueCallbackWithoutMovingInitialValue() throws {
        let ctx = try kirContext(from: """
            fun direct(initial:Any,op:(Any,Long)->Any):Any=(1L..3L).fold(initial,op)
            fun indexed(initial:Any,op:(Int,Any,Char)->Any):Any=('a'..'c').foldIndexed(initial,op)
            fun directLambda():Any=(1L..3L).fold(11){a,b->a}
            fun indexedLambda():Any=('a'..'c').foldIndexed(13){i,a,b->a}
            fun operation(a:Any,b:Long):Any=a
            fun indexedOperation(i:Int,a:Any,b:Char):Any=a
            fun directReference():Any=(1L..3L).fold(15,::operation)
            fun indexedReference():Any=('a'..'c').foldIndexed(17,::indexedOperation)
            """)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, link, opaque) in [
            ("direct", "__kk_range_fold", true),
            ("indexed", "__kk_range_foldIndexed", true),
            ("directLambda", "__kk_range_fold", false),
            ("indexedLambda", "__kk_range_foldIndexed", false),
            ("directReference", "__kk_range_fold", false),
            ("indexedReference", "__kk_range_foldIndexed", false),
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = instruction,
                      symbol == nil, ctx.interner.resolve(callee) == link, canThrow
                else { return nil }
                return args
            }
            #expect(calls.count == 1, "\(name)")
            let arguments = try #require(calls.first)
            #expect(arguments.count == 4, "\(name): \(arguments)")
            func results(named calleeName: String) -> [KIRExprID] {
                function.body.compactMap { instruction in
                    guard case let .call(_, callee, _, result?, _, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == calleeName
                    else { return nil }
                    return result
                }
            }
            let fn = results(named: "kk_function_value_fn_ptr")
            let env = results(named: "kk_function_value_closure_raw")
            #expect(fn.count == (opaque ? 1 : 0), "\(name)")
            #expect(env.count == (opaque ? 1 : 0), "\(name)")
            if opaque, arguments.count == 4 {
                #expect(Array(arguments.suffix(2)) == fn + env)
                #expect(function.params.count == 2)
                if function.params.count == 2 {
                    #expect(kir.arena.expr(arguments[1]) == .symbolRef(function.params[0].symbol))
                    let callbackInputs = function.body.compactMap { instruction -> KIRExprID? in
                        guard case let .call(_, callee, args, _, _, _, _, _) = instruction,
                              ["kk_function_value_fn_ptr", "kk_function_value_closure_raw"]
                                .contains(ctx.interner.resolve(callee)), args.count == 1
                        else { return nil }
                        return args[0]
                    }
                    #expect(callbackInputs.count == 2)
                    #expect(callbackInputs.allSatisfy {
                        kir.arena.expr($0) == .symbolRef(function.params[1].symbol)
                    })
                }
            }
        }
    }

    @Test
    func existingSingleSourceCallbackAdapterRemainsUnchanged() throws {
        let ctx = try kirContext(from: """
            fun forwarded(op:(Long)->String): List<String> = (1L..3L).map(op)
            fun literal(): List<String> = (1L..3L).map { it.toString() }
            """)
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for name in ["forwarded", "literal"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == "__kk_long_range_map"
                    && args.count == 3 && canThrow
            }
            #expect(calls.count == 1, "\(name)")
        }
    }

    private static let declarations = """
        package kotlin.ranges
        class LongRange {
            fun fold(initial:Any, operation:(Any,Long)->Any):Any=operation(initial,1L)
        }
        class CharRange
        fun CharRange.foldIndexed(initial:Any, operation:(Int,Any,Char)->Any):Any=operation(0,initial,'a')
        """
    private static let calls = """
        fun member(r:LongRange,op:(Any,Long)->Any):Any=r.fold(1,op)
        fun safeMember(r:LongRange?,op:(Any,Long)->Any):Any?=r?.fold(1,op)
        fun extensionCall(r:CharRange,op:(Int,Any,Char)->Any):Any=r.foldIndexed(2,op)
        fun safeExtension(r:CharRange?,op:(Int,Any,Char)->Any):Any?=r?.foldIndexed(2,op)
        """

    @Test
    func ordinarySourceAndImportedTargetsKeepBoxedCallbackArguments() throws {
        let source = try kirContext(from: Self.declarations + "\n" + Self.calls)
        try checkOrdinaryCalls(source)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("FoldCallbackProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(moduleName: "FoldCallbackProject", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package consumer
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            import kotlin.ranges.foldIndexed
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkOrdinaryCalls(ctx)
        }
    }

    private func checkOrdinaryCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "LongRange", "fold"].map(ctx.interner.intern)))
        let indexed = try #require(sema.symbols.lookup(fqName: ["kotlin", "ranges", "foldIndexed"].map(ctx.interner.intern)))
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == member }.count == 2)
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == indexed }.count == 2)
        let before = findAllKIRFunctions(in: try #require(ctx.kir))
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, target) in [("member", member), ("safeMember", member),
                               ("extensionCall", indexed), ("safeExtension", indexed)] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let original = try #require(before.first { ctx.interner.resolve($0.name) == name })
            #expect(original.body.contains {
                guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                return symbol == target && args.count == 3
            }, "\(name) original ordinary target")
            if target == indexed {
                // This ordinary top-level extension is inlined; its body
                // invokes the boxed three-input callback, not the range ABI.
                #expect(function.body.filter {
                    guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                    return ctx.interner.resolve(callee) == "kk_function_invoke_3" && args.count == 4
                }.count == 1, "\(name)")
            } else {
                #expect(function.body.contains {
                    guard case let .call(symbol, _, args, _, _, _, _, _) = $0 else { return false }
                    return symbol == target && args.count == 3
                }, "\(name)")
            }
            #expect(!function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ["kk_function_value_fn_ptr", "kk_function_value_closure_raw",
                        "__kk_range_fold", "__kk_range_foldIndexed"].contains(ctx.interner.resolve(callee))
            }, "\(name)")
        }
    }
}

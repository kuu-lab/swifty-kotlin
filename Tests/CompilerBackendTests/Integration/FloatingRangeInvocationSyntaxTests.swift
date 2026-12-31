@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FloatingRangeInvocationSyntaxTests {
    @Test(arguments: ["(1.0..3.0)", "(1.0f..3.0f)", "(1.0..<3.0)", "(1.0f..<3.0f)"], [false, true])
    func bareFloatingEmptinessRequiresInvocation(receiver: String, safe: Bool) throws {
        let prefix = receiver + (safe ? "?." : ".")
        for invoked in [false, true] {
            let path = "/virtual/floating-invocation.kt"
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            let source = "fun probe() = " + prefix + "isEmpty" + (invoked ? "()" : "")
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try CompilerTestSupport.runSema(ctx)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                switch expr {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard ctx.interner.resolve(name) == "isEmpty" else { return nil }
                    return ExprID(rawValue: Int32(index))
                default: return nil
                }
            }
            try #require(calls.count == 1)
            let call = calls[0]
            #expect(ast.arena.isExplicitCall(call) == invoked)
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(sema.bindings.identifierSymbol(for: call) == nil)
            if invoked {
                #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                #expect(sema.bindings.exprType(for: call) == (safe
                    ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType))
            } else {
                #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
                #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
            }
        }
    }

    @Test(arguments: [false, true])
    func authoredFloatingPropertyAndFunctionRemainDistinct(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("FloatingRangeSyntax.kklib")
        let providerPath = "/virtual/floating-owner.kt"
        let provider = """
            package kotlin.ranges
            interface ClosedFloatingPointRange<T> {
                val isEmpty: String
                fun isEmpty(): Boolean
                operator fun contains(value: T): Boolean
            }
            interface OpenEndRange<T> {
                val isEmpty: String
                fun isEmpty(): Boolean
                operator fun contains(value: T): Boolean
            }
            """
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "FloatingRangeSyntax", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        }
        let path = "/virtual/floating-client.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [path] : [providerPath, path],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        if !imported {
            _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        }
        let source = """
            package client
            import kotlin.ranges.ClosedFloatingPointRange
            import kotlin.ranges.OpenEndRange
            fun a(r:ClosedFloatingPointRange<Double>):String=r.isEmpty
            fun b(r:ClosedFloatingPointRange<Float>?):String?=r?.isEmpty
            fun c(r:OpenEndRange<Double>):String=r.isEmpty
            fun d(r:OpenEndRange<Float>?):String?=r?.isEmpty
            fun e(r:ClosedFloatingPointRange<Double>):Boolean=r.isEmpty()
            fun f(r:OpenEndRange<Float>?):Boolean?=r?.isEmpty()
            fun g(r:ClosedFloatingPointRange<Double>):Boolean=r.contains(2.0)
            fun h(r:OpenEndRange<Float>?):Boolean?=r?.contains(2.0f)
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for owner in ["ClosedFloatingPointRange", "OpenEndRange"] {
            let fq = ["kotlin", "ranges", owner, "isEmpty"].map(ctx.interner.intern)
            let property = try #require(sema.symbols.lookupAll(fqName: fq).first {
                sema.symbols.symbol($0)?.kind == .property
            })
            let function = try #require(sema.symbols.lookupAll(fqName: fq).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            let membership = try #require(sema.symbols.lookup(fqName:
                ["kotlin", "ranges", owner, "contains"].map(ctx.interner.intern)))
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.symbols.isSourceBackedSymbol(membership))
            let propertyReads = sema.bindings.identifierSymbols.filter { $0.value == property }.keys
            #expect(propertyReads.count == 2)
            #expect(Set(propertyReads.compactMap { sema.bindings.exprType(for: $0) })
                == Set([sema.types.stringType, sema.types.makeNullable(sema.types.stringType)]))
            for symbol in [function, membership] {
                let calls = sema.bindings.callBindings.filter { $0.value.chosenCallee == symbol }
                #expect(calls.count == 1)
                let expected = owner == "OpenEndRange"
                    ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType
                #expect(calls.keys.allSatisfy { sema.bindings.exprType(for: $0) == expected })
            }
        }
    }
}

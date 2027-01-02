@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct FloatingRangeExplicitTypeArgumentTests {
    @Test(arguments: ["Float", "Double"], [false, true])
    func nongenericFloatingBridgeRejectsExplicitTypeArguments(kind: String, open: Bool) throws {
        let suffix = kind == "Float" ? "f" : ""
        let receiver = "(1.0\(suffix)\(open ? "..<" : "..")4.0\(suffix))"
        for safe in [false, true] {
            for member in ["isEmpty", "contains"] {
                for explicit in [false, true] {
                    let path = "/virtual/floating-range-type-argument.kt"
                    let arguments = member == "isEmpty" ? "()" : "(2.0\(suffix))"
                    let source = "fun probe() = " + receiver + (safe ? "?." : ".")
                        + member + (explicit ? "<String>" : "") + arguments
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path],
                        includeStdlib: false, allowDefaultStdlibLibrary: false)
                    _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
                    try CompilerTestSupport.runSema(ctx)
                    let ast = try #require(ctx.ast)
                    let sema = try #require(ctx.sema)
                    let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                        switch expr {
                        case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                            return ctx.interner.resolve(name) == member ? ExprID(rawValue: Int32(index)) : nil
                        default: return nil
                        }
                    }
                    try #require(calls.count == 1)
                    let call = calls[0]
                    #expect(sema.bindings.callBinding(for: call) == nil)
                    if explicit {
                        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
                        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
                    } else {
                        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                        #expect(sema.bindings.exprType(for: call) == (safe
                            ? sema.types.makeNullable(sema.types.booleanType) : sema.types.booleanType))
                    }
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func actualGenericFloatingDeclarationsRemainApplicable(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = dir.appendingPathComponent("GenericFloating.kklib")
        let provider = """
            package kotlin.ranges
            interface ClosedFloatingPointRange<T> {
             fun <R> isEmpty():R
             fun <R> contains(value:R):R
            }
            interface OpenEndRange<T> {
             fun <R> isEmpty():R
            }
            fun <T,R> OpenEndRange<T>.contains(value:R):R=value
            """
        let client = """
            package client
            import kotlin.ranges.ClosedFloatingPointRange
            import kotlin.ranges.OpenEndRange
            import kotlin.ranges.contains
            fun a(r:ClosedFloatingPointRange<Double>):String=r.isEmpty<String>()
            fun b(r:ClosedFloatingPointRange<Float>?):String?=r?.isEmpty<String>()
            fun c(r:OpenEndRange<Double>):String=r.isEmpty<String>()
            fun d(r:OpenEndRange<Float>?):String?=r?.isEmpty<String>()
            fun e(r:ClosedFloatingPointRange<Double>):String=r.contains<String>("own")
            fun f(r:ClosedFloatingPointRange<Float>?):String?=r?.contains<String>("own")
            fun g(r:OpenEndRange<Double>):String=r.contains<Double,String>("own")
            fun h(r:OpenEndRange<Float>?):String?=r?.contains<Float,String>("own")
            """
        try withTemporaryFile(contents: provider) { producerPath in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "GenericFloating", inputs: [producerPath], outputPath: library.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            for valid in [true, false] {
                let source = valid ? client : client.replacingOccurrences(of: "):String", with: "):Boolean")
                try withTemporaryFile(contents: source) { input in
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [input] : [producerPath, input],
                        searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try CompilerTestSupport.runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let reads = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                        let id = ExprID(rawValue: Int32(index))
                        guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == input
                        else { return nil }
                        switch expr {
                        case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                            return ["isEmpty", "contains"].contains(ctx.interner.resolve(name)) ? id : nil
                        default: return nil
                        }
                    }
                    try #require(reads.count == 8)
                    if valid {
                        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
                    } else {
                        #expect(ctx.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0469", count: 8))
                    }
                    let expectedPaths = [
                        ["kotlin", "ranges", "ClosedFloatingPointRange", "isEmpty"],
                        ["kotlin", "ranges", "ClosedFloatingPointRange", "isEmpty"],
                        ["kotlin", "ranges", "OpenEndRange", "isEmpty"],
                        ["kotlin", "ranges", "OpenEndRange", "isEmpty"],
                        ["kotlin", "ranges", "ClosedFloatingPointRange", "contains"],
                        ["kotlin", "ranges", "ClosedFloatingPointRange", "contains"],
                        ["kotlin", "ranges", "contains"],
                        ["kotlin", "ranges", "contains"],
                    ]
                    for (index, read) in reads.enumerated() {
                        let expected = try #require(sema.symbols.lookup(fqName: expectedPaths[index].map(ctx.interner.intern)))
                        let binding = try #require(sema.bindings.callBinding(for: read))
                        #expect(binding.chosenCallee == expected)
                        #expect(binding.parameterMapping == (index < 4 ? [:] : [0: 0]))
                        #expect(binding.substitutedTypeArguments == [index.isMultiple(of: 2)
                            ? sema.types.doubleType : sema.types.floatType, sema.types.stringType])
                        #expect(sema.bindings.exprType(for: read) == (index.isMultiple(of: 2)
                            ? sema.types.stringType : sema.types.makeNullable(sema.types.stringType)))
                    }
                }
            }
        }
    }
}

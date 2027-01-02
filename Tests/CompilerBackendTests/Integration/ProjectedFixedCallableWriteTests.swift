@testable import CompilerCore
import JVMFrontend
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ProjectedFixedCallableWriteTests {
    @Test(arguments: [false, true])
    func checksConcreteCovariantCallableLowerBound(imported: Bool) throws {
        let dir = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let artifact = dir.appendingPathComponent("ProjectedCallable.kklib")
        let provider = """
            package model
            interface Read<out E>
            interface Invariant<E>
            class Sink<T> {
                fun consume(source: () -> Read<T>): Boolean = false
                fun nullable(source: () -> Read<T?>): Boolean = false
                fun invariant(source: () -> Invariant<T>): Boolean = false
                fun mixed(source: (T) -> T): Boolean = false
                fun read(source: (T) -> Int): Boolean = false
            }
            """
        let valid = """
            package model
            fun Sink<out Int>.fixedBottom(source: () -> Read<Nothing>): Boolean = consume(source)
            fun explicitBottom(s: Sink<*>, source: () -> Read<Nothing>): Boolean = s.consume(source)
            fun Sink<out Int>.nullableBottom(source: () -> Read<Nothing?>): Boolean = nullable(source)
            fun Sink<out Int?>.readNullable(source: (Int?) -> Int): Boolean = read(source)
            fun Sink<*>.readStar(source: (Any?) -> Int): Boolean = read(source)
            fun Sink<Int>.ordinary(source: () -> Read<Int>): Boolean = consume(source)
            """
        let invalid = """
            package model
            fun Sink<out Int>.bad(source: () -> Read<Int>): Boolean = consume(source)
            fun badDirect(s: Sink<*>, source: () -> Read<Int>): Boolean = s.consume(source)
            fun Sink<out Int?>.badNullable(source: () -> Read<Nothing?>): Boolean = consume(source)
            fun Sink<out Int>.badExplicitNullable(source: () -> Read<Int?>): Boolean = nullable(source)
            fun Sink<out Int>.badInvariant(source: () -> Invariant<Nothing>): Boolean = invariant(source)
            fun Sink<out Int>.badMixed(source: (Int) -> Int): Boolean = mixed(source)
            fun Sink<*>.badRead(source: (Int) -> Int): Boolean = read(source)
            """
        try withTemporaryFile(contents: provider) { providerPath in
            if imported {
                let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: CompilerOptions(
                    moduleName: "ProjectedCallable", inputs: [providerPath], outputPath: artifact.path, emit: .library,
                    target: CompilerTestSupport.defaultTargetTriple(), includeStdlib: false, allowDefaultStdlibLibrary: false))
                try #require(result.exitCode == 0, "\(result.diagnostics)")
            }
            for (source, positive) in [(valid, true), (invalid, false)] {
                try withTemporaryFile(contents: source) { clientPath in
                    let ctx = CompilerTestSupport.makeCompilationContext(inputs: imported ? [clientPath] : [providerPath, clientPath],
                        searchPaths: imported ? [artifact.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
                    try CompilerTestSupport.runSema(ctx)
                    let sema = try #require(ctx.sema)
                    let ast = try #require(ctx.ast)
                    let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, String)? in
                        let id = ExprID(rawValue: Int32(index))
                        guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == clientPath else { return nil }
                        let name: InternedString
                        switch expr {
                        case let .call(callee, _, _, _):
                            guard case let .nameRef(n, _) = ast.arena.expr(callee) else { return nil }
                            name = n
                        case let .memberCall(_, n, _, _, _): name = n
                        default: return nil
                        }
                        let text = ctx.interner.resolve(name)
                        guard ["consume", "nullable", "read", "invariant", "mixed"].contains(text) else { return nil }
                        return (id, text)
                    }.sorted { ast.arena.exprRange($0.0)!.start.offset < ast.arena.exprRange($1.0)!.start.offset }
                    let codes = ctx.errorDiagnostics.map(\.code)
                    if positive {
                        #expect(codes.isEmpty, "\(ctx.diagnostics.diagnostics)")
                        #expect(calls.map { $0.1 } == ["consume", "consume", "nullable", "read", "read", "consume"])
                        for (call, name) in calls {
                            let binding = try #require(sema.bindings.callBinding(for: call))
                            let target = try #require(sema.symbols.symbol(binding.chosenCallee))
                            #expect(target.fqName.map(ctx.interner.resolve) == ["model", "Sink", name])
                            #expect(binding.parameterMapping == [0: 0])
                            #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
                        }
                    } else {
                        try #require(codes == ["KSWIFTK-SEMA-VAR-OUT", "KSWIFTK-SEMA-VAR-OUT", "KSWIFTK-SEMA-VAR-OUT",
                                         "KSWIFTK-SEMA-VAR-OUT", "KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-VAR-OUT", "KSWIFTK-SEMA-0473"])
                        try #require(calls.map { $0.1 } == ["consume", "consume", "consume", "nullable", "invariant", "mixed", "read"])
                        for (index, entry) in calls.prefix(6).enumerated() {
                            #expect(sema.bindings.callBinding(for: entry.0) == nil)
                            #expect(sema.bindings.exprType(for: entry.0) == sema.types.errorType)
                            #expect(ctx.errorDiagnostics[index].primaryRange == ast.arena.exprRange(entry.0))
                        }
                    }
                }
            }
        }
    }
}

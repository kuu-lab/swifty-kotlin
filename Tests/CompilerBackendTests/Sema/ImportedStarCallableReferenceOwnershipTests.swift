@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImportedStarCallableReferenceOwnershipTests {
    @Test
    func storedFunctionReferenceUsesItsOwnProjectedOwnerBound() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let providers = [("left", "Boolean"), ("right", "Byte")]
        let providerPaths = providers.map { "/virtual/\($0.0)-reference.kt" }
        let providerSources = providers.map { name, bound in
            """
            package \(name)
            class Bounded<T : \(bound)>(val value: T) {
                fun read(): T = value
                fun transform(op: (T) -> T): T = op(value)
            }
            """
        }
        var libraries: [String] = []
        for (index, provider) in providers.enumerated() {
            let library = directory.appendingPathComponent("\(provider.0).kklib")
            let producer = makeCompilationContext(
                inputs: [providerPaths[index]], moduleName: provider.0, emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPaths[index], contents: Data(providerSources[index].utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
            libraries.append(library.path)
        }
        let path = "/virtual/stored-star-reference-client.kt"
        let positive = """
        import left.Bounded as L
        import right.Bounded as R
        fun l(x:L<*>): Boolean { val read = x::read; return read() }
        fun r(x:R<*>): Byte { val read = x::read; return read() }
        fun lp(x:L<*>): Boolean { val read = x::value; return read() }
        fun rp(x:R<*>): Byte { val read = x::value; return read() }
        fun lo(x:L<out Boolean>): Boolean { val read = x::read; return read() }
        fun ro(x:R<out Byte>): Byte { val read = x::read; return read() }
        fun li(x:L<Boolean>): Boolean { val read = x::read; return read() }
        fun ri(x:R<Byte>): Byte { val read = x::read; return read() }
        """
        let negative = """
        import left.Bounded as L
        import right.Bounded as R
        fun l(x:L<*>): Byte { val read = x::read; return read() }
        fun r(x:R<*>): Boolean { val read = x::read; return read() }
        """
        for searchPaths in [[], libraries, Array(libraries.reversed())] {
            for (client, isNegative) in [(positive, false), (negative, true)] {
                let ctx = makeCompilationContext(
                    inputs: searchPaths.isEmpty ? providerPaths + [path] : [path],
                    searchPaths: searchPaths, includeStdlib: false, allowDefaultStdlibLibrary: false
                )
                if searchPaths.isEmpty {
                    for (providerPath, source) in zip(providerPaths, providerSources) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(source.utf8))
                    }
                }
                _ = ctx.sourceManager.addFile(path: path, contents: Data(client.utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                let ast = try #require(ctx.ast)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                if isNegative {
                    #expect(errors.map(\.code) == [
                        "KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0469",
                        "KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0469",
                    ], "\(errors)")
                } else {
                    #expect(errors.isEmpty, "\(errors)")
                }
                let expected = isNegative ? ["Boolean", "Byte"] : [
                    "Boolean", "Byte", "Boolean", "Byte", "Boolean", "Byte",
                ]
                var actual: [String] = []
                for i in ast.arena.exprs.indices {
                    let id = ExprID(rawValue: Int32(i))
                    guard case let .callableRef(_, member, range) = ast.arena.expr(id),
                          ctx.sourceManager.path(of: range.start.file) == path,
                          ctx.interner.resolve(member) == "read"
                    else { continue }
                    let type = try #require(sema.bindings.exprType(for: id))
                    guard case let .functionType(function) = sema.types.kind(of: type) else {
                        Issue.record("Expected inferred function reference type"); continue
                    }
                    #expect(function.params.isEmpty)
                    actual.append(sema.types.renderType(function.returnType))
                }
                #expect(actual == expected)
            }
        }
    }
}

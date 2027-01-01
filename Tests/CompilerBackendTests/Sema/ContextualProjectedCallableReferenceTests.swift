@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ContextualProjectedCallableReferenceTests {
    @Test
    func contextualFunctionReferenceKeepsReadOnlyOwnerCapture() throws {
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
        let path = "/virtual/contextual-projected-reference-client.kt"
        let positive = """
        import left.Bounded as L
        import right.Bounded as R
        fun l(x:L<*>): () -> Boolean = x::read
        fun r(x:R<*>): () -> Byte = x::read
        fun lp(x:L<*>): () -> Boolean = x::value
        fun rp(x:R<*>): () -> Byte = x::value
        fun lo(x:L<out Boolean>): () -> Boolean = x::read
        fun ro(x:R<out Byte>): () -> Byte = x::read
        fun li(x:L<Boolean>): () -> Boolean = x::read
        fun ri(x:R<Byte>): () -> Byte = x::read
        """
        let negative = """
        import left.Bounded as L
        import right.Bounded as R
        fun l(x:L<*>): () -> Byte = x::read
        fun r(x:R<*>): () -> Boolean = x::read
        fun lt(x:L<*>): ((Boolean) -> Boolean) -> Boolean = x::transform
        fun rt(x:R<out Byte>): ((Byte) -> Byte) -> Byte = x::transform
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
                    #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-TYPE-0001", count: 4), "\(errors)")
                } else {
                    #expect(errors.isEmpty, "\(errors)")
                }
                var selected: [String] = []
                for i in ast.arena.exprs.indices {
                    let id = ExprID(rawValue: Int32(i))
                    guard case let .callableRef(_, member, range) = ast.arena.expr(id),
                          ctx.sourceManager.path(of: range.start.file) == path,
                          ["read", "transform"].contains(ctx.interner.resolve(member))
                    else { continue }
                    let binding = sema.bindings.callableReferenceBinding(for: id)
                    if isNegative {
                        #expect(binding == nil)
                        continue
                    }
                    let chosen = try #require(binding?.chosenCallee)
                    let symbol = try #require(sema.symbols.symbol(chosen))
                    selected.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
                    #expect(binding?.parameterMapping == [:])
                    let type = try #require(sema.bindings.exprType(for: id))
                    guard case let .functionType(function) = sema.types.kind(of: type) else {
                        Issue.record("Expected a callable reference function type"); continue
                    }
                    #expect(function.params.isEmpty)
                    let bound = selected.count.isMultiple(of: 2) ? sema.types.byteType : sema.types.booleanType
                    #expect(sema.types.isSubtype(function.returnType, bound))
                }
                if !isNegative {
                    #expect(selected == Array(repeating: ["left.Bounded.read", "right.Bounded.read"], count: 3).flatMap { $0 })
                }
            }
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SignedFloatingConversionSourceTests {
    @Test(arguments: [false, true])
    func signedFloatingConversionsPreserveBootstrapIdentities(bundled: Bool) throws {
        let usage = """
        fun Int.floatValue(): Float = toFloat()
        fun Long.floatValue(): Float = toFloat()
        fun Long.doubleValue(): Double = toDouble()
        fun Float.keepFloat(): Float = toFloat()
        fun Double.keepDouble(): Double = toDouble()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SignedFloatingConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath] {
                    let source = try #require(sources.first { $0.path == name })
                    _ = context.sourceManager.addFile(
                        path: source.path, contents: source.contents, origin: .bundledStdlib
                    )
                }
            }

            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            let calls = sema.bindings.callBindings.filter { expr, _ in
                guard case .call = ast.arena.expr(expr), let range = ast.arena.exprRange(expr) else {
                    return false
                }
                return context.sourceManager.path(of: range.start.file) == path
            }
            #expect(calls.count == 5)

            let cases = [
                ("Int", "toFloat", sema.types.intType, sema.types.floatType),
                ("Long", "toFloat", sema.types.longType, sema.types.floatType),
                ("Long", "toDouble", sema.types.longType, sema.types.doubleType),
                ("Float", "toFloat", sema.types.floatType, sema.types.floatType),
                ("Double", "toDouble", sema.types.doubleType, sema.types.doubleType),
            ]
            for (owner, name, receiver, result) in cases {
                let identity = receiver == result
                let fqName = (identity ? ["kotlin", owner, name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                }
                #expect(overloads.count == 1, "\(owner).\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "\(owner).\(name)")
                #expect(signature.returnType == result)
                #expect(!signature.canThrow)
                #expect(symbol.flags.contains(.compilerDefinedMember) == identity)
                let sourceExpected = bundled && !identity
                #expect(symbol.flags.contains(.synthetic) != sourceExpected)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (sourceExpected ? bridgePath : nil))
            }
        }
    }
}

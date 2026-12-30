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
        fun Double.floatValue(): Float = toFloat()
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
            #expect(calls.count == 6)

            let cases = [
                ("Int", "toFloat", sema.types.intType, sema.types.floatType, "kk_int_to_float"),
                ("Long", "toFloat", sema.types.longType, sema.types.floatType, "kk_long_to_float"),
                ("Long", "toDouble", sema.types.longType, sema.types.doubleType, "kk_long_to_double"),
                ("Double", "toFloat", sema.types.doubleType, sema.types.floatType, "kk_double_to_float"),
                ("Float", "toFloat", sema.types.floatType, sema.types.floatType, "kk_primitive_identity"),
                ("Double", "toDouble", sema.types.doubleType, sema.types.doubleType, "kk_primitive_identity"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let identity = receiver == result
                let nominal = identity || (!bundled && owner == "Double" && name == "toFloat")
                let fqName = (nominal ? ["kotlin", owner, name] : ["kotlin", name]).map(context.interner.intern)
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
                #expect(symbol.flags.contains(.compilerDefinedMember) == nominal)
                let sourceExpected = bundled && receiver != result
                #expect(symbol.flags.contains(.synthetic) != sourceExpected)
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (sourceExpected ? bridgePath : nil))
            }
        }
    }
}

extension SignedFloatingConversionSourceTests {
    @Test
    func bareDoubleNarrowingHasOrdinaryOwnerInNestedReceiverScope() throws {
        let ctx = try semaContext(from: """
            class Empty
            class Other
            fun Other.toFloat(): Float = 9.0f
            fun Double.probe(): Empty.() -> Float = { toFloat() }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "toFloat", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Double", "toFloat"])
        #expect(symbol.flags.contains(.compilerDefinedMember))
        #expect(sema.symbols.functionSignature(for: callee)?.receiverType == sema.types.doubleType)
        #expect(sema.symbols.functionSignature(for: callee)?.returnType == sema.types.floatType)
        let packageAdapters = sema.symbols.lookupAll(fqName: ["kotlin", "toFloat"].map(ctx.interner.intern))
        #expect(!packageAdapters.contains { sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.doubleType })
    }
}

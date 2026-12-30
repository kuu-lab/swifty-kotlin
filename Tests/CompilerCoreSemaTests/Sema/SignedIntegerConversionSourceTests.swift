@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SignedIntegerConversionSourceTests {
    @Test(arguments: [false, true])
    func signedNarrowingUsesBundledOverloadsWhenPresent(bundled: Bool) throws {
        let usage = """
        fun Int.narrowByte(): Byte = toByte()
        fun Int.narrowShort(): Short = toShort()
        fun Long.narrowByte(): Byte = toByte()
        fun Long.narrowShort(): Short = toShort()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SignedIntegerConversions.kt"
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
            #expect(calls.count == 4)

            let cases = [
                ("Int", "toByte", sema.types.intType, sema.types.byteType, "kk_int_to_byte"),
                ("Int", "toShort", sema.types.intType, sema.types.shortType, "kk_int_to_short"),
                ("Long", "toByte", sema.types.longType, sema.types.byteType, "kk_long_to_byte"),
                ("Long", "toShort", sema.types.longType, sema.types.shortType, "kk_long_to_short"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let nominal = !bundled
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
                #expect(symbol.flags.contains(.synthetic) != bundled)
                #expect(symbol.flags.contains(.compilerDefinedMember) == nominal)
                do {
                    let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern)
                    #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                        guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                        return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                    })
                }
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}

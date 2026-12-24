@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IntUnsignedConversionSourceTests {
    @Test(arguments: [false, true])
    func intUnsignedConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        let usage = """
        fun Int.uByteValue(): UByte = toUByte()
        fun Int.uShortValue(): UShort = toUShort()
        fun Int.uIntValue(): UInt = toUInt()
        fun Int.uLongValue(): ULong = toULong()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/IntUnsignedConversions.kt"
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
                ("Int", "toUByte", sema.types.intType, sema.types.ubyteType, "kk_int_to_ubyte"),
                ("Int", "toUShort", sema.types.intType, sema.types.ushortType, "kk_int_to_ushort"),
                ("Int", "toUInt", sema.types.intType, sema.types.uintType, "kk_int_to_uint"),
                ("Int", "toULong", sema.types.intType, sema.types.ulongType, "kk_int_to_ulong"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let fqName = ["kotlin", name].map(context.interner.intern)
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
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}

@Suite
struct LongUnsignedConversionSourceTests {
    @Test(arguments: [false, true])
    func longUnsignedConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        let usage = """
        fun Long.uByteValue(): UByte = toUByte()
        fun Long.uShortValue(): UShort = toUShort()
        fun Long.uIntValue(): UInt = toUInt()
        fun Long.uLongValue(): ULong = toULong()
        fun ULong.sharedUIntValue(): UInt = toUInt()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/LongUnsignedConversions.kt"
            let sharedBridgePath = "__bundled_native/UnsignedConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath, sharedBridgePath] {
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
                ("Long", "toUByte", sema.types.longType, sema.types.ubyteType, "kk_long_to_ubyte"),
                ("Long", "toUShort", sema.types.longType, sema.types.ushortType, "kk_long_to_ushort"),
                ("Long", "toUInt", sema.types.longType, sema.types.uintType, "kk_long_to_uint"),
                ("Long", "toULong", sema.types.longType, sema.types.ulongType, "kk_long_to_ulong"),
                ("ULong", "toUInt", sema.types.ulongType, sema.types.uintType, "kk_long_to_uint"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let fqName = ["kotlin", name].map(context.interner.intern)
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
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                let expectedPath = owner == "ULong" ? sharedBridgePath : bridgePath
                #expect(sourcePath == (bundled ? expectedPath : nil))
            }
        }
    }
}

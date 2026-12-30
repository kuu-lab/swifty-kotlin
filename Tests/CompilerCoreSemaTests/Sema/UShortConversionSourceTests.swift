@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UShortConversionSourceTests {
    @Test(arguments: [false, true])
    func ushortConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        let usage = """
        fun UShort.toByteValue(): Byte = toByte()
        fun UShort.toShortValue(): Short = toShort()
        fun UShort.toIntValue(): Int = toInt()
        fun UShort.toLongValue(): Long = toLong()
        fun UShort.toFloatValue(): Float = toFloat()
        fun UShort.toDoubleValue(): Double = toDouble()
        fun UShort.toUByteValue(): UByte = toUByte()
        fun UShort.toUIntValue(): UInt = toUInt()
        fun UShort.toULongValue(): ULong = toULong()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/UShortConversions.kt"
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
            #expect(calls.count == 9)

            let cases = [
                ("toByte", sema.types.byteType, "kk_ushort_to_byte"),
                ("toShort", sema.types.shortType, "kk_ushort_to_short"),
                ("toInt", sema.types.intType, "kk_ushort_to_int"),
                ("toLong", sema.types.longType, "kk_ushort_to_long"),
                ("toFloat", sema.types.floatType, "kk_ushort_to_float"),
                ("toDouble", sema.types.doubleType, "kk_ushort_to_double"),
                ("toUByte", sema.types.ubyteType, "kk_ushort_to_ubyte"),
                ("toUInt", sema.types.uintType, "kk_ushort_to_uint"),
                ("toULong", sema.types.ulongType, "kk_ushort_to_ulong"),
            ]
            for (name, result, linkName) in cases {
                let nominal = !bundled
                let fqName = (nominal ? ["kotlin", "UShort", name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == sema.types.ushortType && signature.parameterTypes.isEmpty
                }
                #expect(overloads.count == 1, "UShort.\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "UShort.\(name)")
                #expect(signature.returnType == result)
                #expect(symbol.flags.contains(.synthetic) != bundled)
                #expect(symbol.flags.contains(.compilerDefinedMember) == nominal)
                let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", "UShort", name]).map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                    guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                    return signature.receiverType == sema.types.ushortType && signature.parameterTypes.isEmpty
                })
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}

@Suite
struct UIntConversionSourceTests {
    private static let usage = """
        fun UInt.toByteValue(): Byte = toByte()
        fun UInt.toShortValue(): Short = toShort()
        fun UInt.toIntValue(): Int = toInt()
        fun UInt.toLongValue(): Long = toLong()
        fun UInt.toFloatValue(): Float = toFloat()
        fun UInt.toDoubleValue(): Double = toDouble()
        fun UInt.toUByteValue(): UByte = toUByte()
        fun UInt.toUShortValue(): UShort = toUShort()
        fun UInt.toULongValue(): ULong = toULong()
        """

    @Test(arguments: [false, true])
    func implicitUIntConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        try withTemporaryFile(contents: Self.usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/UIntConversions.kt"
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
            let sema = try #require(context.sema)
            try assertUIntConversions(in: context, nominal: !bundled) { id in
                guard let symbol = sema.symbols.symbol(id) else { return false }
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                return symbol.flags.contains(.synthetic) != bundled
                    && sourcePath == (bundled ? bridgePath : nil)
            }
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func implicitUIntConversionsKeepOrdinaryLinkedDeclaration(mode: NativeStdlibOwnershipMode) throws {
        let context = try mode.context(for: Self.usage)
        try assertUIntConversions(in: context, nominal: false) { id in mode.matchesOrigin(of: id, in: context) }
    }

    private func assertUIntConversions(in context: CompilationContext, nominal: Bool, matchesOrigin: (SymbolID) -> Bool) throws {
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlin.UInt")
        })
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = sema.bindings.callBindings.filter { expr, _ in
            guard case .call = ast.arena.expr(expr) else { return false }
            return isUserSourceExpr(expr, in: context)
        }
        #expect(calls.count == 9)
        let cases = [
            ("toByte", sema.types.byteType, "kk_uint_to_byte"),
            ("toShort", sema.types.shortType, "kk_uint_to_short"),
            ("toInt", sema.types.intType, "kk_uint_to_int"),
            ("toLong", sema.types.longType, "kk_uint_to_long"),
            ("toFloat", sema.types.floatType, "kk_uint_to_float"),
            ("toDouble", sema.types.doubleType, "kk_uint_to_double"),
            ("toUByte", sema.types.ubyteType, "kk_uint_to_ubyte"),
            ("toUShort", sema.types.ushortType, "kk_uint_to_ushort"),
            ("toULong", sema.types.ulongType, "kk_uint_to_ulong"),
        ]
        for (name, result, link) in cases {
            let fqName = (nominal ? ["kotlin", "UInt", name] : ["kotlin", name]).map(context.interner.intern)
            let overloads = sema.symbols.lookupAll(fqName: fqName).filter { id in
                guard let signature = sema.symbols.functionSignature(for: id) else { return false }
                return signature.receiverType == sema.types.uintType && signature.parameterTypes.isEmpty
            }
            let id = try #require(overloads.count == 1 ? overloads.first : nil, "UInt.\(name)")
            let signature = try #require(sema.symbols.functionSignature(for: id))
            #expect(calls.values.filter { $0.chosenCallee == id }.count == 1)
            #expect(signature.returnType == result)
            #expect(!signature.canThrow)
            #expect(matchesOrigin(id))
            #expect(sema.symbols.symbol(id)?.flags.contains(.compilerDefinedMember) == nominal)
            let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", "UInt", name]).map(context.interner.intern)
            #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                return signature.receiverType == sema.types.uintType && signature.parameterTypes.isEmpty
            })
            #expect(sema.symbols.externalLinkName(for: id) == link)
        }
    }
}

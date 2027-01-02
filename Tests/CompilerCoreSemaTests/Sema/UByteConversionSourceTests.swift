@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UByteConversionSourceTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func narrowUnsignedConversionsKeepOneOrdinaryOwnerInFullRoutes(mode: NativeStdlibOwnershipMode) throws {
        let receiverTargets = [
            ("UByte", ["Byte", "Short", "Int", "Long", "Float", "Double", "UInt", "ULong", "UShort"]),
            ("UShort", ["Byte", "Short", "Int", "Long", "Float", "Double", "UByte", "UInt", "ULong"]),
        ]
        let source = receiverTargets.flatMap { receiver, targets in
            targets.flatMap { target in
                let name = "to" + target
                return [
                    "fun direct\(receiver)\(target)(value: \(receiver)): \(target) = value.\(name)()",
                    """
                    fun \(receiver).nested\(receiver)\(target)(): \(target) {
                        fun local(): \(target) = \(name)()
                        return local()
                    }
                    """,
                ]
            }
        }.joined(separator: "\n") + "\n" + """
        fun UByte.toByte(offset: Int): String = "ubyte"
        fun UShort.toByte(offset: Int): String = "ushort"
        fun lexicalByte(value: UByte): String = value.toByte(1)
        fun lexicalShort(value: UShort): String = value.toByte(2)
        """
        let context = try mode.context(for: source)
        let sema = try #require(context.sema)
        let interner = context.interner
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let calls = sema.bindings.callBindings.filter { isUserSourceExpr($0.key, in: context) }
        let primitiveTypes: [String: TypeID] = [
            "Byte": sema.types.byteType, "Short": sema.types.shortType, "Int": sema.types.intType,
            "Long": sema.types.longType, "Float": sema.types.floatType, "Double": sema.types.doubleType,
            "UByte": sema.types.ubyteType, "UShort": sema.types.ushortType,
            "UInt": sema.types.uintType, "ULong": sema.types.ulongType,
        ]
        let nominal = mode == .none
        var selected: Set<SymbolID> = []
        for (receiver, targets) in receiverTargets {
            let receiverType = try #require(primitiveTypes[receiver])
            for target in targets {
                let name = "to" + target
                let expectedType = try #require(primitiveTypes[target])
                let fqName = (nominal ? ["kotlin", receiver, name] : ["kotlin", name]).map(interner.intern)
                let opposingOwner = (nominal ? ["kotlin", name] : ["kotlin", receiver, name]).map(interner.intern)
                func matches(_ id: SymbolID) -> Bool {
                    guard let signature = sema.symbols.functionSignature(for: id) else { return false }
                    return signature.receiverType == receiverType && signature.parameterTypes.isEmpty
                }
                let candidates = sema.symbols.lookupAll(fqName: fqName).filter(matches)
                try #require(candidates.count == 1, "\(receiver).\(name)")
                let owner = try #require(candidates.first)
                #expect(selected.insert(owner).inserted)
                #expect(mode.matchesOrigin(of: owner, in: context))
                #expect(sema.symbols.symbol(owner)?.flags.contains(.compilerDefinedMember) == nominal)
                #expect(sema.symbols.externalLinkName(for: owner)
                    == "kk_\(receiver.lowercased())_to_\(target.lowercased())")
                let signature = try #require(sema.symbols.functionSignature(for: owner))
                #expect(signature.returnType == expectedType)
                #expect(!signature.canThrow)
                #expect(sema.symbols.lookupAll(fqName: opposingOwner).filter(matches).isEmpty)
                // Explicit receiver and a nested function's lexical outer
                // receiver must both bind the actual same declaration.
                #expect(calls.values.filter { $0.chosenCallee == owner }.count == 2,
                        "\(receiver).\(name)")
            }
            let user = try #require(sema.symbols.lookupByShortName(interner.intern("toByte")).first { candidate in
                guard let symbol = sema.symbols.symbol(candidate),
                      symbol.declSite.map({ context.sourceManager.origin(of: $0.start.file) == .user }) == true,
                      let signature = sema.symbols.functionSignature(for: candidate)
                else { return false }
                return signature.receiverType == receiverType && signature.parameterTypes == [sema.types.intType]
            })
            #expect(sema.symbols.functionSignature(for: user)?.returnType == sema.types.stringType)
            #expect(calls.values.filter { $0.chosenCallee == user }.count == 1)
        }
        #expect(selected.count == 18)
    }

    @Test(arguments: [false, true])
    func ubyteConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        let usage = """
        fun UByte.toByteValue(): Byte = toByte()
        fun UByte.toShortValue(): Short = toShort()
        fun UByte.toIntValue(): Int = toInt()
        fun UByte.toLongValue(): Long = toLong()
        fun UByte.toFloatValue(): Float = toFloat()
        fun UByte.toDoubleValue(): Double = toDouble()
        fun UByte.toUIntValue(): UInt = toUInt()
        fun UByte.toULongValue(): ULong = toULong()
        fun UByte.toUShortValue(): UShort = toUShort()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/UByteConversions.kt"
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
                ("toByte", sema.types.byteType, "kk_ubyte_to_byte"),
                ("toShort", sema.types.shortType, "kk_ubyte_to_short"),
                ("toInt", sema.types.intType, "kk_ubyte_to_int"),
                ("toLong", sema.types.longType, "kk_ubyte_to_long"),
                ("toFloat", sema.types.floatType, "kk_ubyte_to_float"),
                ("toDouble", sema.types.doubleType, "kk_ubyte_to_double"),
                ("toUInt", sema.types.uintType, "kk_ubyte_to_uint"),
                ("toULong", sema.types.ulongType, "kk_ubyte_to_ulong"),
                ("toUShort", sema.types.ushortType, "kk_ubyte_to_ushort"),
            ]
            for (name, result, linkName) in cases {
                let nominal = !bundled
                let fqName = (nominal ? ["kotlin", "UByte", name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == sema.types.ubyteType && signature.parameterTypes.isEmpty
                }
                #expect(overloads.count == 1, "UByte.\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "UByte.\(name)")
                #expect(signature.returnType == result)
                #expect(symbol.flags.contains(.synthetic) != bundled)
                #expect(symbol.flags.contains(.compilerDefinedMember) == nominal)
                let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", "UByte", name]).map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                    guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                    return signature.receiverType == sema.types.ubyteType && signature.parameterTypes.isEmpty
                })
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}

@Suite
struct ULongConversionSourceTests {
    private static let usage = """
        fun ULong.toByteValue(): Byte = toByte()
        fun ULong.toShortValue(): Short = toShort()
        fun ULong.toIntValue(): Int = toInt()
        fun ULong.toLongValue(): Long = toLong()
        fun ULong.toFloatValue(): Float = toFloat()
        fun ULong.toDoubleValue(): Double = toDouble()
        fun ULong.toUByteValue(): UByte = toUByte()
        fun ULong.toUShortValue(): UShort = toUShort()
        fun ULong.toUIntValue(): UInt = toUInt()
        """

    @Test(arguments: [false, true])
    func implicitULongConversionsUseNativeSourceOnlyWhenPresent(bundled: Bool) throws {
        try withTemporaryFile(contents: Self.usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/UnsignedConversions.kt"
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
            try assertULongConversions(in: context, nominal: !bundled) { id in
                guard let symbol = sema.symbols.symbol(id) else { return false }
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                return symbol.flags.contains(.synthetic) != bundled
                    && sourcePath == (bundled ? bridgePath : nil)
            }
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func implicitULongConversionsKeepOrdinaryLinkedDeclaration(mode: NativeStdlibOwnershipMode) throws {
        let context = try mode.context(for: Self.usage)
        try assertULongConversions(in: context, nominal: false) { id in mode.matchesOrigin(of: id, in: context) }
    }

    private func assertULongConversions(in context: CompilationContext, nominal: Bool, matchesOrigin: (SymbolID) -> Bool) throws {
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlin.ULong")
        })
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = sema.bindings.callBindings.filter { expr, _ in
            guard case .call = ast.arena.expr(expr) else { return false }
            return isUserSourceExpr(expr, in: context)
        }
        #expect(calls.count == 9)
        let cases = [
            ("toByte", sema.types.byteType, "kk_ulong_to_byte"),
            ("toShort", sema.types.shortType, "kk_ulong_to_short"),
            ("toInt", sema.types.intType, "kk_ulong_to_int"),
            ("toLong", sema.types.longType, "kk_ulong_to_long"),
            ("toFloat", sema.types.floatType, "kk_ulong_to_float"),
            ("toDouble", sema.types.doubleType, "kk_ulong_to_double"),
            ("toUByte", sema.types.ubyteType, "kk_ulong_to_ubyte"),
            ("toUShort", sema.types.ushortType, "kk_ulong_to_ushort"),
            ("toUInt", sema.types.uintType, "kk_long_to_uint"),
        ]
        for (name, result, link) in cases {
            let fqName = (nominal ? ["kotlin", "ULong", name] : ["kotlin", name]).map(context.interner.intern)
            let overloads = sema.symbols.lookupAll(fqName: fqName).filter { id in
                guard let signature = sema.symbols.functionSignature(for: id) else { return false }
                return signature.receiverType == sema.types.ulongType && signature.parameterTypes.isEmpty
            }
            let id = try #require(overloads.count == 1 ? overloads.first : nil, "ULong.\(name)")
            let signature = try #require(sema.symbols.functionSignature(for: id))
            #expect(calls.values.filter { $0.chosenCallee == id }.count == 1)
            #expect(signature.returnType == result)
            #expect(!signature.canThrow)
            #expect(matchesOrigin(id))
            #expect(sema.symbols.symbol(id)?.flags.contains(.compilerDefinedMember) == nominal)
            let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", "ULong", name]).map(context.interner.intern)
            #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                return signature.receiverType == sema.types.ulongType && signature.parameterTypes.isEmpty
            })
            #expect(sema.symbols.externalLinkName(for: id) == link)
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CharDoubleConversionOwnershipTests {
    @Test func bundledCharDoubleConversionPreservesTypeAndRoute() throws {
        let path = "char-double-probe.kt"
        let ctx = try makeCompilationContext(
            inputs: [path],
            bundledStdlibFiles: ["kotlin/text/CharCodeUnitConversions.kt"]
        )
        let caller = """
        fun asDouble(value: Char): Double = value.toDouble()
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let fqName = ["kotlin", "text", "toDouble"].map(ctx.interner.intern)
        let matching = sema.symbols.lookupAll(fqName: fqName).filter { id in
            sema.symbols.functionSignature(for: id)?.receiverType == sema.types.charType
        }
        #expect(matching.count == 1)
        let chosen = try #require(matching.first)
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
        #expect(sema.symbols.functionSignature(for: chosen)?.returnType == sema.types.doubleType)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == chosen })
        let body = try findKIRFunctionBody(named: "asDouble", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            guard case let .call(callee, _, arguments, _, _, _, _, _) = instruction else { return false }
            return callee == chosen && arguments.count == 1
        })
    }
}

@Suite
struct CharNullableConversionOwnershipTests {
    @Test(arguments: ["toDouble", "toIntOrNull", "toDoubleOrNull"])
    func conversionsRequireStdlib(name: String) throws {
        let ctx = makeContextFromSource("fun convert(c: Char) = c.\(name)()")
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains(name)
        })
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "text", name].map(ctx.interner.intern)
        #expect(!sema.symbols.lookupAll(fqName: fqName).contains {
            sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.charType
        })
    }

    @Test func bundledCharNullableConversionsPreserveTypesAndRoute() throws {
        let path = "char-nullable-probe.kt"
        let ctx = try makeCompilationContext(
            inputs: [path],
            bundledStdlibFiles: ["kotlin/text/CharNullableConversions.kt"]
        )
        let caller = """
        fun asInt(value: Char): Int? = value.toIntOrNull()
        fun asDouble(value: Char): Double? = value.toDoubleOrNull()
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(caller.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (function, name, primitive) in [
            ("asInt", "toIntOrNull", sema.types.intType),
            ("asDouble", "toDoubleOrNull", sema.types.doubleType),
        ] {
            let fqName = ["kotlin", "text", name].map(ctx.interner.intern)
            let matching = sema.symbols.lookupAll(fqName: fqName).filter { id in
                sema.symbols.functionSignature(for: id)?.receiverType == sema.types.charType
            }
            #expect(matching.count == 1)
            let chosen = try #require(matching.first)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            #expect(sema.symbols.functionSignature(for: chosen)?.returnType == sema.types.makeNullable(primitive))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == chosen })
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(callee, _, arguments, _, _, _, _, _) = instruction else { return false }
                return callee == chosen && arguments.count == 1
            })
        }
    }
}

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
                #expect(!symbol.flags.contains(.compilerDefinedMember))
                let otherOwner = ["kotlin", owner, name].map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                    guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                })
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
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/LongUnsignedConversions.kt"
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
                ("Long", "toUByte", sema.types.longType, sema.types.ubyteType, "kk_long_to_ubyte"),
                ("Long", "toUShort", sema.types.longType, sema.types.ushortType, "kk_long_to_ushort"),
                ("Long", "toUInt", sema.types.longType, sema.types.uintType, "kk_long_to_uint"),
                ("Long", "toULong", sema.types.longType, sema.types.ulongType, "kk_long_to_ulong"),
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
                #expect(!symbol.flags.contains(.compilerDefinedMember))
                let otherOwner = ["kotlin", owner, name].map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains {
                    guard let signature = sema.symbols.functionSignature(for: $0) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                })
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (bundled ? bridgePath : nil))
            }
        }
    }
}

@Suite
struct PrimitiveConversionExplicitTypeArgumentTests {
    private func sourceFiles(_ withSource: Bool) -> [String] {
        withSource ? [
            "kotlin/internal/Annotations.kt",
            "native/UIntConversions.kt",
            "native/SignedIntegerConversions.kt",
            "native/IntUnsignedConversions.kt",
            "native/UnsignedConversions.kt",
            "native/SignedFloatingConversions.kt",
            "native/SmallSignedConversions.kt",
        ] : []
    }

    @Test(arguments: [false, true])
    func nonGenericConversionsRejectExplicitTypeArguments(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun a(x: UInt): Int = x.toInt<String>()
        fun b(x: Long?): Byte? = x?.toByte<Int>()
        fun c(x: Int): UInt = x.toUInt<String>()
        fun d(x: ULong?): Long? = x?.toLong<Int>()
        fun e(x: Long): Float = x.toFloat<String>()
        fun f(x: UInt?): Double? = x?.toDouble<Int>()
        fun g(x: Short): UByte = x.toUByte<String>()
        fun h(x: Byte?): UShort? = x?.toUShort<Int>()
        """, expecting: [.error(count: 8)], bundledStdlibFiles: sourceFiles(withSource))
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall:
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
                #expect(sema.bindings.callBinding(for: id) == nil)
                observed += 1
            default: continue
            }
        }
        #expect(observed == 8)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.allSatisfy {
            $0.primaryRange.map { ctx.sourceManager.origin(of: $0.start.file) == .user } ?? false
        })
    }

    @Test(arguments: [false, true])
    func explicitGenericLexicalConversionsUseOrdinaryBinding(withSource: Bool) throws {
        let ctx = try semaContext(from: """
        fun a(x: UInt): String {
            fun <T> UInt.toInt(): String = "uint"
            return x.toInt<String>()
        }
        fun b(x: Long?): String? {
            fun <T> Long.toByte(): String = "long"
            return x?.toByte<String>()
        }
        fun c(x: Int): String {
            fun <T> Int.toUInt(): String = "int"
            return x.toUInt<String>()
        }
        fun d(x: ULong?): String? {
            fun <T> ULong.toLong(): String = "ulong"
            return x?.toLong<String>()
        }
        fun sameA(x: UInt): Int {
            fun <T> UInt.toInt(): Int = 991
            return x.toInt<String>()
        }
        fun sameB(x: Long?): Byte? {
            fun <T> Long.toByte(): Byte = 99
            return x?.toByte<String>()
        }
        fun sameC(x: Int): UInt {
            fun <T> Int.toUInt(): UInt = 991u
            return x.toUInt<String>()
        }
        fun sameD(x: ULong?): Long? {
            fun <T> ULong.toLong(): Long = 991L
            return x?.toLong<String>()
        }
        """, bundledStdlibFiles: sourceFiles(withSource))
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var observed = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall:
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.flags.contains(.localFunction))
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
                observed += 1
            default: continue
            }
        }
        #expect(observed == 8)
    }

    @Test(arguments: [false, true])
    func ordinaryPrimitiveConversionsRemainAvailable(withSource: Bool) throws {
        _ = try semaContext(from: """
        fun a(x: UInt): Int = x.toInt()
        fun b(x: Long?): Byte? = x?.toByte()
        fun c(x: Int): UInt = x.toUInt()
        fun d(x: ULong?): Long? = x?.toLong()
        fun e(x: Long): Float = x.toFloat()
        fun f(x: UInt?): Double? = x?.toDouble()
        fun g(x: Short): UByte = x.toUByte()
        fun h(x: Byte?): UShort? = x?.toUShort()
        """, bundledStdlibFiles: sourceFiles(withSource))
    }
}

@Suite
struct SignedUnsignedExtensionLexicalAuthorityTests {
    @Test(arguments: [false, true], [false, true])
    func intLongUnsignedConversionsUseOrdinaryLexicalExtensions(bundled: Bool, sameResult: Bool) throws {
        let cases = ["Int", "Long"].flatMap { receiver in
            ["UByte", "UShort", "UInt", "ULong"].map { result in (receiver, result) }
        }
        let usage = cases.enumerated().map { index, row in
            let (receiver, result) = row
            let name = "to\(result)"
            let type = sameResult ? result : "String"
            let value = sameResult ? (result == "ULong" ? "7UL" : "7u") : "\"lexical\""
            return """
            fun \(receiver).\(name)(): \(type) = \(value)
            fun \(receiver)?.\(name)(): \(type) = \(value)
            fun direct\(index)(x: \(receiver)): \(type) = x.\(name)()
            fun safe\(index)(x: \(receiver)?): \(type)? = x?.\(name)()
            fun \(receiver).implicit\(index)(): \(type) = \(name)()
            fun reference\(index)(x: \(receiver)): () -> \(type) = x::\(name)
            fun nullable\(index)(x: \(receiver)?): \(type) = x.\(name)()
            fun generic\(index)(x: \(receiver)): String {
                fun <T> \(receiver).\(name)(): String = "generic"
                return x.\(name)<String>()
            }
            """
        }.joined(separator: "\n")
        let files = bundled ? [
            "kotlin/internal/Annotations.kt", "native/IntUnsignedConversions.kt",
            "native/LongUnsignedConversions.kt",
        ] : []
        let context = try semaContext(from: usage, bundledStdlibFiles: files)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var selected = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let chosen: SymbolID?
            switch expr {
            case .call, .memberCall, .safeMemberCall:
                chosen = sema.bindings.callBinding(for: id)?.chosenCallee
            case .callableRef:
                chosen = sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                    ?? sema.bindings.identifierSymbol(for: id)
            default: continue
            }
            guard let symbol = chosen.flatMap(sema.symbols.symbol) else {
                Issue.record("Missing ordinary signed-to-unsigned lexical call binding")
                continue
            }
            #expect(symbol.declSite?.start.file == range.start.file)
            #expect(!symbol.flags.contains(.compilerDefinedMember))
            selected += 1
        }
        #expect(selected == 48)
    }
}

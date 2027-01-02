@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct SignedWidthConversionSourceTests {
    @Test(arguments: [false, true])
    func signedWidthConversionsPreserveBootstrapIdentities(bundled: Bool) throws {
        let usage = """
        fun Int.widen(): Long = toLong()
        fun Long.narrow(): Int = toInt()
        fun Int.keepInt(): Int = toInt()
        fun Long.keepLong(): Long = toLong()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SignedWidthConversions.kt"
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
                ("Int", "toLong", sema.types.intType, sema.types.longType, "kk_int_to_long"),
                ("Long", "toInt", sema.types.longType, sema.types.intType, "kk_long_to_int"),
                ("Int", "toInt", sema.types.intType, sema.types.intType, "kk_primitive_identity"),
                ("Long", "toLong", sema.types.longType, sema.types.longType, "kk_primitive_identity"),
            ]
            for (owner, name, receiver, result, linkName) in cases {
                let identity = receiver == result
                let nominal = identity || !bundled
                let fqName = (nominal ? ["kotlin", owner, name] : ["kotlin", name]).map(context.interner.intern)
                let overloads = sema.symbols.lookupAll(fqName: fqName).filter { symbol in
                    guard let signature = sema.symbols.functionSignature(for: symbol) else { return false }
                    return signature.receiverType == receiver && signature.parameterTypes.isEmpty
                }
                let oppositeFQName = (nominal ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern)
                #expect(!sema.symbols.lookupAll(fqName: oppositeFQName).contains { candidate in
                    guard let other = sema.symbols.functionSignature(for: candidate) else { return false }
                    return other.receiverType == receiver && other.returnType == result && other.parameterTypes.isEmpty
                }, "\(owner).\(name) must not have a second owner")
                #expect(overloads.count == 1, "\(owner).\(name)")
                let id = try #require(overloads.first)
                let symbol = try #require(sema.symbols.symbol(id))
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let targets = calls.values.filter { $0.chosenCallee == id }
                #expect(targets.count == 1, "\(owner).\(name)")
                #expect(signature.returnType == result)
                #expect(!signature.canThrow)
                #expect(symbol.flags.contains(.compilerDefinedMember))
                let sourceExpected = bundled && receiver != result
                #expect(sema.symbols.annotations(for: id).contains {
                    $0.annotationFQName == "kotlin.internal.KsPrimitiveMember"
                } == sourceExpected)
                #expect(symbol.flags.contains(.synthetic) != sourceExpected)
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (sourceExpected ? bridgePath : nil))
            }
        }
    }

    @Test(arguments: [SourceOrigin.user, .residualStdlib, .bundledStdlib])
    func primitiveMemberMarkerRequiresAuthoredOriginAndExactShape(origin: SourceOrigin) throws {
        let path = "primitive-member-authority-probe.kt"
        let ctx = try makeCompilationContext(inputs: [path], bundledStdlibFiles: ["kotlin/internal/Annotations.kt"])
        let source = """
        package kotlin
        @kotlin.internal.KsPrimitiveMember @kotlin.internal.KsSymbolName("fixture_member")
        public external fun Int.fixtureMember(): Int
        @kotlin.internal.KsPrimitiveMember @kotlin.internal.KsSymbolName("fixture_nullable")
        public external fun Int?.fixtureNullable(): Int
        @kotlin.internal.KsPrimitiveMember @kotlin.internal.KsSymbolName("fixture_arity")
        public external fun Int.fixtureArity(value: Int): Int
        @kotlin.internal.KsPrimitiveMember @kotlin.internal.KsSymbolName("fixture_generic")
        public external fun <T> Int.fixtureGeneric(): Int
        """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        for name in ["fixtureMember", "fixtureNullable", "fixtureArity", "fixtureGeneric"] {
            let symbol = try #require(sema.symbols.lookupAll(fqName: ["kotlin", name].map(ctx.interner.intern)).first)
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.compilerDefinedMember)
                == (origin == .bundledStdlib && name == "fixtureMember"))
        }
    }

    @Test
    func nonStdlibImportedPrimitiveMemberMarkerDoesNotElevate() throws {
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        defer { try? FileManager.default.removeItem(at: library) }
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"MarkerProbe","metadata":"metadata.bin"}"#
            .write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let record = MetadataRecord(
            kind: .function, callableBodyOrigin: .noSourceBody, mangledName: "fixture_member",
            fqName: "kotlin.fixtureMember", arity: 0, receiverOwnerFQName: "kotlin.Int",
            typeSignature: "F0<RI,I>", externalLinkName: "fixture_member",
            annotations: [
                MetadataAnnotationRecord(annotationFQName: "kotlin.internal.KsPrimitiveMember", retention: .binary),
                MetadataAnnotationRecord(annotationFQName: "kotlin.internal.KsSymbolName", arguments: ["\"fixture_member\""])
            ]
        )
        try MetadataEncoder().serializeCompactIndexed([record]).write(to: library.appendingPathComponent("metadata.bin"))
        try withTemporaryFile(contents: "fun probe(value: Int): Int = value.fixtureMember()") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path])
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let symbol = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "fixtureMember"].map(ctx.interner.intern)).first)
            _ = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(!ctx.diagnostics.hasError)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == symbol })
            #expect(sema.symbols.annotations(for: symbol).contains { $0.annotationFQName == "kotlin.internal.KsPrimitiveMember" })
            #expect(!sema.symbols.isImportedStdlibSymbol(symbol))
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.compilerDefinedMember) == false)
        }
    }

    @Test(arguments: [false, true])
    func explicitSignedWidthConversionsBindOrdinaryDeclarations(bundled: Bool) throws {
        let context = try semaContext(from: """
        fun Int?.toLong(): String = "nullable int"
        fun Long?.toInt(): String = "nullable long"
        fun direct(value: Int): Long = value.toLong()
        fun narrow(value: Long): Int = value.toInt()
        fun safeWiden(value: Int?): Long? = value?.toLong()
        fun safeNarrow(value: Long?): Int? = value?.toInt()
        fun nullableInt(value: Int?): String = value.toLong()
        fun nullableLong(value: Long?): String = value.toInt()
        """, bundledStdlibFiles: bundled ? [
            "kotlin/internal/Annotations.kt", "native/SignedWidthConversions.kt",
        ] : [])
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var direct = 0, safe = 0, lexical = 0
        var declarations: Set<SymbolID> = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let isSafe: Bool
            switch expression {
            case .memberCall: isSafe = false
            case .safeMemberCall: isSafe = true
            default: continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            #expect(signature.parameterTypes.isEmpty && binding.parameterMapping.isEmpty)
            if receiver == sema.types.makeNullable(sema.types.intType)
                || receiver == sema.types.makeNullable(sema.types.longType) {
                #expect(!isSafe)
                #expect(signature.returnType == sema.types.stringType)
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                #expect(symbol.declSite.flatMap { context.sourceManager.origin(of: $0.start.file) } == .user)
                #expect(!symbol.flags.contains(.compilerDefinedMember))
                lexical += 1
                continue
            }
            #expect(receiver == sema.types.intType || receiver == sema.types.longType)
            let widen = receiver == sema.types.intType
            let result = widen ? sema.types.longType : sema.types.intType
            let owner = widen ? "Int" : "Long"
            let name = widen ? "toLong" : "toInt"
            let package = bundled ? ["kotlin", name] : ["kotlin", owner, name]
            #expect(symbol.fqName == package.map(context.interner.intern))
            #expect(signature.returnType == result && !signature.canThrow)
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == (widen ? "kk_int_to_long" : "kk_long_to_int"))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee) == bundled)
            #expect(symbol.flags.contains(.compilerDefinedMember))
            #expect(sema.bindings.exprType(for: id) == (isSafe ? sema.types.makeNullable(result) : result))
            declarations.insert(binding.chosenCallee)
            if isSafe { safe += 1 } else { direct += 1 }
        }
        #expect(direct == 2 && safe == 2 && lexical == 2)
        #expect(declarations.count == 2)
    }

    @Test(arguments: [false, true])
    func signedWidthShadowAndExplicitGenericSyntaxRemainOrdinary(bundled: Bool) throws {
        let files = bundled ? ["kotlin/internal/Annotations.kt", "native/SignedWidthConversions.kt"] : []
        let context = try semaContext(from: """
        fun Int.toLong(): String = "shadow int"
        fun Long.toInt(): String = "shadow long"
        fun direct(value: Int): Long = value.toLong()
        fun safe(value: Long?): Int? = value?.toInt()
        fun genericWiden(value: Int): String {
            fun <T> Int.toLong(): String = "generic"
            return value.toLong<String>()
        }
        fun genericNarrow(value: Long?): String? {
            fun <T> Long.toInt(): String = "generic"
            return value?.toInt<String>()
        }
        """, bundledStdlibFiles: files)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var ordinary = 0, generic = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            switch ast.arena.expr(id) {
            case .memberCall, .safeMemberCall:
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                if signature.typeParameterSymbols.isEmpty {
                    #expect(symbol.flags.contains(.compilerDefinedMember))
                    #expect(signature.returnType == sema.types.longType || signature.returnType == sema.types.intType)
                    ordinary += 1
                } else {
                    #expect(!symbol.flags.contains(.compilerDefinedMember))
                    #expect(symbol.declSite.flatMap { context.sourceManager.origin(of: $0.start.file) } == .user)
                    #expect(signature.returnType == sema.types.stringType)
                    generic += 1
                }
            default: continue
            }
        }
        #expect(ordinary == 2 && generic == 2)
        let invalid = try semaContext(from: """
        fun bad(value: Int): Long = value.toLong<String>()
        fun badSafe(value: Long?): Int? = value?.toInt<String>()
        """, expecting: [.error(count: 2)], bundledStdlibFiles: files)
        let invalidSema = try #require(invalid.sema)
        let invalidAST = try #require(invalid.ast)
        let calls = invalidAST.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard let range = invalidAST.arena.exprRange($0),
                  invalid.sourceManager.origin(of: range.start.file) == .user else { return false }
            switch invalidAST.arena.expr($0) {
            case .memberCall, .safeMemberCall: return true
            default: return false
            }
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy { invalidSema.bindings.callBinding(for: $0) == nil })
    }

    @Test(arguments: [false, true])
    func smallSignedConversionsPreserveBootstrapIdentities(bundled: Bool) throws {
        let usage = """
        fun Byte.byteUIntValue(): UInt = toUInt()
        fun Byte.byteULongValue(): ULong = toULong()
        fun Byte.byteFloatValue(): Float = toFloat()
        fun Byte.byteDoubleValue(): Double = toDouble()
        fun Byte.byteUByteValue(): UByte = toUByte()
        fun Byte.byteUShortValue(): UShort = toUShort()
        fun Byte.byteIntValue(): Int = toInt()
        fun Byte.byteLongValue(): Long = toLong()
        fun Byte.byteShortValue(): Short = toShort()
        fun Byte.byteByteValue(): Byte = toByte()
        fun Short.shortUIntValue(): UInt = toUInt()
        fun Short.shortULongValue(): ULong = toULong()
        fun Short.shortFloatValue(): Float = toFloat()
        fun Short.shortDoubleValue(): Double = toDouble()
        fun Short.shortUByteValue(): UByte = toUByte()
        fun Short.shortUShortValue(): UShort = toUShort()
        fun Short.shortByteValue(): Byte = toByte()
        fun Short.shortIntValue(): Int = toInt()
        fun Short.shortLongValue(): Long = toLong()
        fun Short.shortShortValue(): Short = toShort()
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SmallSignedConversions.kt"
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
            #expect(calls.count == 20)

            let cases = [
                ("Byte", "toUInt", sema.types.byteType, sema.types.uintType, "kk_int_to_uint", true),
                ("Byte", "toULong", sema.types.byteType, sema.types.ulongType, "kk_int_to_ulong", true),
                ("Byte", "toFloat", sema.types.byteType, sema.types.floatType, "kk_int_to_float", true),
                ("Byte", "toDouble", sema.types.byteType, sema.types.doubleType, "kk_int_to_double_bits", true),
                ("Byte", "toUByte", sema.types.byteType, sema.types.ubyteType, "kk_int_to_ubyte", true),
                ("Byte", "toUShort", sema.types.byteType, sema.types.ushortType, "kk_int_to_ushort", true),
                ("Byte", "toInt", sema.types.byteType, sema.types.intType, "kk_primitive_identity", false),
                ("Byte", "toLong", sema.types.byteType, sema.types.longType, "kk_primitive_identity", false),
                ("Byte", "toShort", sema.types.byteType, sema.types.shortType, "kk_primitive_identity", false),
                ("Byte", "toByte", sema.types.byteType, sema.types.byteType, "kk_primitive_identity", false),
                ("Short", "toUInt", sema.types.shortType, sema.types.uintType, "kk_int_to_uint", true),
                ("Short", "toULong", sema.types.shortType, sema.types.ulongType, "kk_int_to_ulong", true),
                ("Short", "toFloat", sema.types.shortType, sema.types.floatType, "kk_int_to_float", true),
                ("Short", "toDouble", sema.types.shortType, sema.types.doubleType, "kk_int_to_double_bits", true),
                ("Short", "toUByte", sema.types.shortType, sema.types.ubyteType, "kk_int_to_ubyte", true),
                ("Short", "toUShort", sema.types.shortType, sema.types.ushortType, "kk_int_to_ushort", true),
                ("Short", "toByte", sema.types.shortType, sema.types.byteType, "kk_int_to_byte", true),
                ("Short", "toInt", sema.types.shortType, sema.types.intType, "kk_primitive_identity", false),
                ("Short", "toLong", sema.types.shortType, sema.types.longType, "kk_primitive_identity", false),
                ("Short", "toShort", sema.types.shortType, sema.types.shortType, "kk_primitive_identity", false),
            ]
            for (owner, name, receiver, result, linkName, sourceBacked) in cases {
                let nominal = linkName == "kk_primitive_identity" || (!bundled && !sema.types.isUnsigned(result))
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
                if receiver != result {
                    let otherOwner = (nominal ? ["kotlin", name] : ["kotlin", owner, name]).map(context.interner.intern)
                    #expect(!sema.symbols.lookupAll(fqName: otherOwner).contains { candidate in
                        guard let signature = sema.symbols.functionSignature(for: candidate) else { return false }
                        return signature.receiverType == receiver && signature.returnType == result
                            && signature.parameterTypes.isEmpty
                    })
                }
                let sourceExpected = bundled && sourceBacked
                #expect(symbol.flags.contains(.synthetic) != sourceExpected)
                #expect(sema.symbols.externalLinkName(for: id) == linkName)
                let sourcePath = symbol.declSite.map { context.sourceManager.path(of: $0.start.file) }
                #expect(sourcePath == (sourceExpected ? bridgePath : nil))
            }
        }
    }
    @Test(arguments: [false, true])
    func explicitWideningUsesOrdinaryPrimitiveDeclarations(bundled: Bool) throws {
        let usage = """
        fun Byte.toInt(): String = "shadow"
        fun Byte?.toInt(): String = "nullable"
        fun direct(b: Byte, s: Short, nb: Byte?, ns: Short?) {
            val a: Short = b.toShort()
            val c: Int = b.toInt()
            val d: Long = b.toLong()
            val e: Int = s.toInt()
            val f: Long = s.toLong()
            val g: Short? = nb?.toShort()
            val h: Int? = nb?.toInt()
            val i: Long? = nb?.toLong()
            val j: Int? = ns?.toInt()
            val k: Long? = ns?.toLong()
            val lexical: String = nb.toInt()
            val arity: () -> Short = b::toShort
            val brity: () -> Long = b::toLong
            val crity: () -> Int = b::toInt
            val drity: () -> Int = s::toInt
            val erity: () -> Long = s::toLong
        }
        """
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", "__bundled_native/SmallSignedConversions.kt"] {
                    let source = try #require(sources.first { $0.path == name })
                    _ = context.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
                }
            }
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            var calls = 0
            var safeCalls = 0
            var references = 0
            var nullableExtensionCalls = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), context.sourceManager.path(of: range.start.file) == path else { continue }
                let symbol: SymbolID
                let safe: Bool
                switch expr {
                case .memberCall, .safeMemberCall:
                    symbol = try #require(sema.bindings.callBindings[id]).chosenCallee
                    safe = if case .safeMemberCall = expr { true } else { false }
                    if sema.symbols.symbol(symbol)?.declSite?.start.file == range.start.file {
                        #expect(sema.symbols.functionSignature(for: symbol)?.returnType == sema.types.stringType)
                        #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                        nullableExtensionCalls += 1
                        continue
                    }
                    calls += 1
                    if safe { safeCalls += 1 }
                case .callableRef:
                    symbol = try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee ?? sema.bindings.identifierSymbol(for: id))
                    safe = false
                    references += 1
                default:
                    continue
                }
                let declaration = try #require(sema.symbols.symbol(symbol))
                let signature = try #require(sema.symbols.functionSignature(for: symbol))
                let name = context.interner.resolve(declaration.name)
                let receiver = try #require(signature.receiverType)
                #expect(receiver == sema.types.byteType || receiver == sema.types.shortType)
                #expect(declaration.flags.contains(.compilerDefinedMember))
                #expect(sema.symbols.externalLinkName(for: symbol) == "kk_primitive_identity")
                #expect(signature.parameterTypes.isEmpty)
                let expected = try #require([
                    "toShort": sema.types.shortType, "toInt": sema.types.intType, "toLong": sema.types.longType,
                ][name])
                #expect(signature.returnType == expected)
                if case .callableRef = expr { continue }
                #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(expected) : expected))
            }
            #expect(calls == 10)
            #expect(safeCalls == 5)
            #expect(references == 5)
            #expect(nullableExtensionCalls == 1)
        }
    }


    @Test(arguments: [false, true], [false, true])
    func unsignedNarrowConversionsPreserveLexicalPriority(bundled: Bool, sameResult: Bool) throws {
        let cases = ["Byte", "Short"].flatMap { receiver in
            ["UInt", "ULong", "UByte", "UShort"].map { result in (receiver, result) }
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
            """
        }.joined(separator: "\n")
        try withTemporaryFile(contents: usage) { path in
            let context = makeCompilationContext(inputs: [path])
            let bridgePath = "__bundled_native/SmallSignedConversions.kt"
            if bundled {
                let sources = try BundledStdlib.collectBundledStdlibSources()
                for name in ["__bundled_kotlin/internal/Annotations.kt", bridgePath] {
                    let source = try #require(sources.first { $0.path == name })
                    _ = context.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
                }
            }
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            let ast = try #require(context.ast)
            let sema = try #require(context.sema)
            var selected = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), context.sourceManager.path(of: range.start.file) == path
                else { continue }
                let chosen: SymbolID?
                switch expr {
                case .call, .memberCall, .safeMemberCall:
                    chosen = sema.bindings.callBindings[id]?.chosenCallee
                case .callableRef:
                    chosen = sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                        ?? sema.bindings.identifierSymbol(for: id)
                default: continue
                }
                let symbol = try #require(chosen.flatMap(sema.symbols.symbol))
                #expect(symbol.declSite?.start.file == range.start.file)
                #expect(!symbol.flags.contains(.compilerDefinedMember))
                selected += 1
            }
            #expect(selected == 40)
        }
    }


    private func makeConversionArtifact(
        _ records: [MetadataRecord], precomputed: Bool = false
    ) throws -> URL {
        let artifact = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: artifact.appendingPathComponent("inline-kir"), withIntermediateDirectories: true
        )
        try Data().write(to: artifact.appendingPathComponent("stdlib.o"))
        let target = defaultTargetTriple()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "FixtureStdlib",
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "compilerVersion": CompilerBuildInfo.version,
            "metadata": "metadata.bin",
            "precomputedSyntheticStubs": precomputed,
            "bundledMemberIndex": "bundled-members.bin",
            "inlineKIRDir": "inline-kir",
            "objects": ["stdlib.o"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: artifact.appendingPathComponent("manifest.json"))
        try MetadataEncoder().serializeCompactIndexed(records).write(to: artifact.appendingPathComponent("metadata.bin"))
        try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
            .write(to: artifact.appendingPathComponent("bundled-members.bin"))
        return artifact
    }

    @Test(arguments: [false, true])
    func onlyPrecomputedNominalUnsignedStubsRequireRebuilding(precomputed: Bool) throws {
        let record = MetadataRecord(
            kind: .function, callableBodyOrigin: .noSourceBody, mangledName: "kk_int_to_uint",
            fqName: "kotlin.Byte.toUInt", receiverOwnerFQName: "kotlin.Byte",
            typeSignature: "F0<RB,UI>", externalLinkName: "kk_int_to_uint"
        )
        let artifact = try makeConversionArtifact([record], precomputed: precomputed)
        defer { try? FileManager.default.removeItem(at: artifact) }
        _ = try semaContext(
            from: "fun probe() {}",
            expecting: precomputed ? [
                .error("KSWIFTK-LIB-0024", containing: "Rebuild the stdlib with --stdlib-only --emit library"),
                .error("KSWIFTK-LIB-0020"),
            ] : [],
            stdlibLibraryPath: artifact.path
        )
    }

    @Test(arguments: [false, true])
    func obsoleteWideSignedUnsignedNominalStubsRequireRebuilding(precomputed: Bool) throws {
        for (owner, receiver, stem) in [("Int", "I", "int"), ("Long", "J", "long")] {
            for (name, result, suffix) in [
                ("toUByte", "UB", "ubyte"), ("toUShort", "US", "ushort"),
                ("toUInt", "UI", "uint"), ("toULong", "UJ", "ulong"),
            ] {
                let link = "kk_\(stem)_to_\(suffix)"
                let record = MetadataRecord(
                    kind: .function, callableBodyOrigin: .noSourceBody, mangledName: link,
                    fqName: "kotlin.\(owner).\(name)", receiverOwnerFQName: "kotlin.\(owner)",
                    typeSignature: "F0<R\(receiver),\(result)>", externalLinkName: link
                )
                let artifact = try makeConversionArtifact([record], precomputed: precomputed)
                defer { try? FileManager.default.removeItem(at: artifact) }
                _ = try semaContext(
                    from: "fun probe() {}",
                    expecting: precomputed ? [
                        .error("KSWIFTK-LIB-0024", containing: "Rebuild the stdlib with --stdlib-only --emit library"),
                        .error("KSWIFTK-LIB-0020"),
                    ] : [],
                    stdlibLibraryPath: artifact.path
                )
            }
        }
    }

    @Test
    func authoredAndSignedConversionsRemainLoadable() throws {
        let records = [
            MetadataRecord(
                kind: .function, callableBodyOrigin: .noSourceBody, mangledName: "kk_int_to_float",
                fqName: "kotlin.Byte.toFloat", receiverOwnerFQName: "kotlin.Byte",
                typeSignature: "F0<RB,F>", externalLinkName: "kk_int_to_float"
            ),
            MetadataRecord(
                kind: .function, callableBodyOrigin: .noSourceBody, mangledName: "kk_int_to_uint",
                fqName: "kotlin.toUInt", receiverOwnerFQName: "kotlin.Short",
                typeSignature: "F0<RS,UI>", externalLinkName: "kk_int_to_uint",
                annotations: [MetadataAnnotationRecord(annotationFQName: "kotlin.internal.KsSymbolName")]
            ),
        ]
        let artifact = try makeConversionArtifact(records, precomputed: true)
        defer { try? FileManager.default.removeItem(at: artifact) }
        _ = try semaContext(from: "fun probe() {}", stdlibLibraryPath: artifact.path)
    }

    @Test
    func importedUnsignedExtensionStaysInLexicalScope() throws {
        // The current encoded authored declaration has a primitive receiver
        // owner for lookup, but its lexical FQName is the kotlin package.
        let record = MetadataRecord(
            kind: .function, callableBodyOrigin: .noSourceBody, mangledName: "kk_int_to_uint",
            fqName: "kotlin.toUInt", arity: 0, receiverOwnerFQName: "kotlin.Byte",
            typeSignature: "F0<RB,UI>", externalLinkName: "kk_int_to_uint"
        )
        let artifact = try makeConversionArtifact([record])
        defer { try? FileManager.default.removeItem(at: artifact) }
        let cases = [
            ("fun Byte.toUInt(): String = \"lexical\"\nfun Byte.convert(): String = toUInt()", false),
            ("fun Byte.convert(): UInt = toUInt()", true),
        ]
        for (usage, importsDeclaration) in cases {
            try withTemporaryFile(contents: usage) { path in
                let context = makeCompilationContext(inputs: [path], stdlibLibraryPath: artifact.path)
                try runSema(context)
                #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
                let ast = try #require(context.ast)
                let sema = try #require(context.sema)
                let call = try #require(sema.bindings.callBindings.first { expr, _ in
                    guard case .call = ast.arena.expr(expr),
                          let range = ast.arena.exprRange(expr)
                    else { return false }
                    return context.sourceManager.path(of: range.start.file) == path
                }?.value)
                let chosen = try #require(sema.symbols.symbol(call.chosenCallee))
                if importsDeclaration {
                    #expect(sema.symbols.isImportedStdlibSymbol(chosen.id))
                    #expect(sema.symbols.externalLinkName(for: chosen.id) == "kk_int_to_uint")
                } else {
                    #expect(chosen.declSite.map { context.sourceManager.path(of: $0.start.file) } == path)
                    #expect(!sema.symbols.isImportedStdlibSymbol(chosen.id))
                }
            }
        }
    }

}

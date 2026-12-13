#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ByteStringBuilderContractTests {
    private var unsafeWarning: String {
        "This is a unsafe API and its use may corrupt the data stored in a byte string. "
            + "Make sure you fully read and understand documentation of the declaration that is marked as an unsafe API."
    }


    private func makeContractContext(_ source: String, allowDefaultStdlibLibrary: Bool) throws -> CompilationContext {
        let selectedLibrary = allowDefaultStdlibLibrary
            ? try #require(CompilerOptions.defaultStdlibLibraryPath, "Shared stdlib artifact must be published") : nil
        let inputPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [inputPath], includeStdlib: true, stdlibLibraryPath: selectedLibrary,
                                         allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        #expect(ctx.options.stdlibLibraryPath == selectedLibrary)
        #expect(ctx.options.includeStdlib == !allowDefaultStdlibLibrary)
        if let selectedLibrary {
            let directory = URL(fileURLWithPath: selectedLibrary, isDirectory: true)
            let data = try Data(contentsOf: directory.appendingPathComponent("manifest.json"))
            let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(manifest["moduleName"] as? String == "KSwiftKStdlib")
            #expect(manifest["formatVersion"] as? Int == 2)
            #expect(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
            #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        }
        return ctx
    }

    private func checkContractProvenance(_ ctx: CompilationContext, library: Bool) throws {
        let sema = try #require(ctx.sema)
        for name in ["kotlinx.io.bytestring.ByteStringBuilder", "kotlinx.io.bytestring.unsafe.UnsafeByteStringApi"] {
            let id = try #require(sema.symbols.lookupAll(fqName: name.split(separator: ".").map {
                ctx.interner.intern(String($0))
            }).first { sema.symbols.symbol($0)?.kind == .class || sema.symbols.symbol($0)?.kind == .annotationClass })
            #expect(sema.symbols.symbol(id)?.flags.contains(.importedLibrary) == library,
                    "\(name) must come from the requested source/library mode")
        }
    }

    @Test(arguments: [true, false])
    func builderExtensionsRequireImport(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.ByteStringBuilder
        import kotlinx.io.bytestring.ByteString
        fun use(builder: ByteStringBuilder) {
            builder.append(ByteString())
        }
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0002"])
    }

    @Test(arguments: [true, false])
    func implicitBuilderExtensionsRequireImport(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.ByteStringBuilder
        fun ByteStringBuilder.use() {
            append(128U)
            append(1, 2, 3)
        }
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.count == 2,
                "Both unimported extensions must fail: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [true, false])
    func builderHasNoExtraToByteArrayMember(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.ByteStringBuilder
        fun use(builder: ByteStringBuilder) = builder.toByteArray()
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test(arguments: [true, false])
    func unsafeAccessRequiresErrorLevelOptIn(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringOperations
        fun use() = UnsafeByteStringOperations.wrapUnsafe(byteArrayOf(1))
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try? runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("UnsafeByteStringApi")
        }
        #expect(!diagnostics.isEmpty)
        #expect(diagnostics.allSatisfy { $0.severity == .error })
        #expect(diagnostics.allSatisfy { $0.message.contains(unsafeWarning) })
    }

    @Test(arguments: [true, false])
    func publishedBackingArrayRemainsInternal(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.ByteString
        fun use(bytes: ByteString) = bytes.getBackingArrayReference()
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try? runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [true, false])
    func byteStringAnnotationsSurviveSourceAndLibraryImport(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("fun main() = 0", allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        let sema = try #require(ctx.sema)
        func symbols(_ name: String) -> [SymbolID] {
            sema.symbols.lookupAll(fqName: name.split(separator: ".").map { ctx.interner.intern(String($0)) })
        }
        func annotated(_ id: SymbolID, _ name: String) -> Bool {
            sema.symbols.annotations(for: id).contains {
                $0.annotationFQName == name || $0.annotationFQName.hasSuffix("." + name)
            }
        }
        let emptyFactory = try #require(symbols("kotlinx.io.bytestring.ByteString").first {
            sema.symbols.symbol($0)?.kind == .function && sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
        })
        #expect(annotated(emptyFactory, "JsName"))
        #expect(sema.symbols.annotations(for: emptyFactory).contains { $0.arguments.joined().contains("EmptyByteString") })

        let getter = try #require(symbols("kotlinx.io.bytestring.ByteString.getBackingArrayReference").first)
        #expect(sema.symbols.symbol(getter)?.visibility == .internal)
        #expect(annotated(getter, "PublishedApi"))
        let appendable = try #require(symbols("kotlinx.io.bytestring.encodeToAppendable").first)
        #expect(annotated(appendable, "IgnorableReturnValue"))

        let marker = try #require(symbols("kotlinx.io.bytestring.unsafe.UnsafeByteStringApi").first)
        #expect(annotated(marker, "MustBeDocumented"))
        let annotations = sema.symbols.annotations(for: marker)
        #expect(annotations.contains { $0.annotationFQName.hasSuffix("Retention") && $0.arguments.joined().contains("BINARY") })
        #expect(annotations.contains { $0.annotationFQName.hasSuffix("RequiresOptIn") && $0.arguments.joined().contains("ERROR") })
        let requiresOptIn = try #require(annotations.first { $0.annotationFQName.hasSuffix("RequiresOptIn") })
        let message = try #require(requiresOptIn.arguments.first { $0.hasPrefix("message=") })
        #expect(message.dropFirst("message=".count).replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "+", with: "") == unsafeWarning)
    }

    @Test(arguments: [true, false])
    func unsignedFactoryAndDirectUnsafeCallbackKeepClientContracts(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try makeContractContext("""
        import kotlinx.io.bytestring.ByteString
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringOperations
        fun use(first: UByte, second: UByte) {
            val bytes = ByteString(first, second)
            UnsafeByteStringOperations.withByteArrayUnsafe(bytes) { println(it.size) }
        }
        """, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        try runSema(ctx)
        try checkContractProvenance(ctx, library: allowDefaultStdlibLibrary)
        let diagnostics = ctx.diagnostics.diagnostics
        let optIn = diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("UnsafeByteStringApi") }
        #expect(!optIn.isEmpty)
        #expect(optIn.allSatisfy { $0.severity == .error })
        #expect(optIn.allSatisfy { $0.message.contains(unsafeWarning) })
        #expect(!diagnostics.contains { $0.message.contains("ExperimentalUnsignedTypes") })
        #expect(diagnostics.filter { $0.severity == .error }.count == optIn.count,
                "Only the direct unsafe callback must require opt-in: \(diagnostics)")
        let sema = try #require(ctx.sema)
        let factories = sema.symbols.lookupAll(fqName: "kotlinx.io.bytestring.ByteString"
            .split(separator: ".").map { ctx.interner.intern(String($0)) })
        let unsigned = factories.filter { id in
            guard let signature = sema.symbols.functionSignature(for: id) else { return false }
            return signature.valueParameterIsVararg == [true] && signature.parameterTypes == [sema.types.ubyteType]
        }
        #expect(unsigned.count == 1, "Unsigned vararg keeps its distinct scalar element type")
    }
}

@Suite
struct ByteShortOverloadResolutionTests {
    @Test func unsignedLiteralComparisonVarargsPreferUInt() throws {
        let ctx = try semaContext(from: """
        fun main() {
            println(maxOf(1u, 2u, 3u, 4u))
            println(minOf(1u, 2u, 3u, 4u))
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OPT-IN", atLeast: true)], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["maxOf", "minOf"] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                guard case let .call(callee, _, args, _) = expr, args.count == 4,
                      case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return false }
                return ctx.interner.resolve(identifier) == name
            })
            #expect(sema.bindings.exprType(for: call) == sema.types.uintType)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(signature.parameterTypes == [sema.types.uintType, sema.types.uintType])
            #expect(signature.valueParameterIsVararg == [false, true])
        }
        let warnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ExperimentalUnsignedTypes")
        }
        #expect(warnings.count == 2)
    }

    @Test func testIntegerLiteralsResolveAndBindToVarargElementType() throws {
        let source = """
            package sample
            fun f(vararg bytes: Byte): Int = bytes.size
            fun f(vararg bytes: UByte): Int = bytes.size
            fun unsigned(vararg bytes: UByte): Int = bytes.size
            fun wider(vararg values: Byte): Int = 1
            fun wider(vararg values: Int): Int = 2
            fun narrower(vararg values: Byte): Int = 1
            fun narrower(vararg values: Short): Int = 2
            fun main() {
                f(65, 66)
                f(-1, 127)
                unsigned(255u)
                wider(42)
                narrower(43)
            }
            """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Integer literals should resolve as vararg elements: \(ctx.diagnostics.diagnostics.map { $0.message })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let literal = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case let .intLiteral(value, _) = expr { return value == 65 }
            return false
        })
        #expect(sema.bindings.exprType(for: literal) == sema.types.byteType)
        let unsignedLiteral = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case let .uintLiteral(value, _) = expr { return value == 255 }
            return false
        })
        #expect(sema.bindings.exprType(for: unsignedLiteral) == sema.types.ubyteType)
        let intLiteral = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case let .intLiteral(value, _) = expr { return value == 42 }
            return false
        })
        #expect(sema.bindings.exprType(for: intLiteral) == sema.types.intType)
        let shortLiteral = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case let .intLiteral(value, _) = expr { return value == 43 }
            return false
        })
        #expect(sema.bindings.exprType(for: shortLiteral) == sema.types.shortType)
    }

    @Test func testOutOfRangeVarargLiteralDoesNotNarrowToByte() throws {
        let source = """
            package sample
            fun onlyByte(vararg bytes: Byte): Int = bytes.size
            fun main() { onlyByte(128) }
            """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func testByteAndShortOverloadsAndArrayLiteralNarrowing() throws {
        let sources: [String] = [
            """
            package sample0

            fun f(x: Byte): String = "byte"
            fun f(x: Short): String = "short"

            fun main() {
                println(f(1.toByte()))
                println(f(1.toShort()))
            }
            """,
            """
            package sample1

            fun main() {
                val bytes = byteArrayOf(1, 2, 3)
                bytes[0] = 9
                val shorts = shortArrayOf(1, 2, 3)
                shorts[0] = 9
                bytes.binarySearch(3)
                shorts.binarySearch(2)
            }
            """,
        ]

        let ctx = try semaContext(from: sources, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Expected Byte/Short overloads and array operations to resolve without errors: \(ctx.diagnostics.diagnostics.map { $0.message })")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        let toByteCall = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == ctx.interner.intern("toByte")
        }, "Expected 1.toByte() call")
        #expect(sema.bindings.exprType(for: toByteCall) == sema.types.byteType, "1.toByte() should have type Byte")

        let toShortCall = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else { return false }
            return callee == ctx.interner.intern("toShort")
        }, "Expected 1.toShort() call")
        #expect(sema.bindings.exprType(for: toShortCall) == sema.types.shortType, "1.toShort() should have type Short")
    }
}

@Suite
struct ByteArrayConstructorResolutionTests {
    @Test
    func initializerResolvesToBundledSource() throws {
        let ctx = try semaContext(from: """
        fun make(size: Int): ByteArray = ByteArray(size) { (it + 1).toByte() }
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected ByteArray initializer to resolve cleanly: \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callExpr = try #require(userCall(named: "ByteArray", arity: 2, ast: ast, ctx: ctx))
        let chosenCallee = try #require(
            sema.bindings.callBinding(for: callExpr)?.chosenCallee,
            "Expected ByteArray(size, init) to bind a source-backed declaration"
        )

        #expect(sema.symbols.isSourceBackedSymbol(chosenCallee))
        #expect(sema.symbols.externalLinkName(for: chosenCallee) == nil)
        #expect(sema.bindings.stdlibSpecialCallKind(for: callExpr) == nil)
    }

    @Test
    func sizeOnlyRemainsCompilerProvidedSpecialCall() throws {
        let ctx = try semaContext(from: """
        fun make(size: Int): ByteArray = ByteArray(size)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected ByteArray size-only allocation to resolve cleanly: \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callExpr = try #require(userCall(named: "ByteArray", arity: 1, ast: ast, ctx: ctx))

        #expect(sema.bindings.callBinding(for: callExpr)?.chosenCallee == nil)
        #expect(sema.bindings.stdlibSpecialCallKind(for: callExpr) == .arrayConstructor)
    }

    private func userCall(
        named expectedName: String,
        arity: Int,
        ast: ASTModule,
        ctx: CompilationContext
    ) -> ExprID? {
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, arguments, range) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else {
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == expectedName,
                  arguments.count == arity
            else {
                continue
            }
            return exprID
        }
        return nil
    }
}
#endif

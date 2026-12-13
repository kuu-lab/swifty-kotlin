@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericNumericInputLiteralTests {
    private func context(_ source: String, library: Bool, cache: Bool) throws -> CompilationContext {
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], frontendFlags: cache ? ["sema-cache"] : [],
                                         includeStdlib: true,
                                         stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        #expect(ctx.options.stdlibLibraryPath == artifact)
        #expect(ctx.options.includeStdlib == !library)
        return ctx
    }

    private func sourceFixture(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
    }

    @Test
    func setOfContextualizesBareIntegerLiteralToInferredLongElementType() throws {
        let ctx = try context("""
        fun main() {
            val values = setOf(1, 1L)
            println(values.size)
        }
        """, library: false, cache: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sourcePath = try #require(ctx.options.inputs.first)
        let setOfCall = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "setOf",
                  let range = ast.arena.exprRange(ExprID(rawValue: Int32(index))),
                  ctx.sourceManager.path(of: range.start.file) == sourcePath
            else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }.first)

        guard case let .call(_, _, arguments, _) = ast.arena.expr(setOfCall) else {
            Issue.record("Expected setOf call")
            return
        }
        let binding = try #require(sema.bindings.callBinding(for: setOfCall))
        let inferredType = try #require(binding.substitutedTypeArguments.first)
        #expect(
            inferredType == sema.types.longType,
            "setOf element type: \(sema.types.renderType(inferredType))"
        )
        let firstArgumentType = sema.bindings.exprType(for: arguments[0].expr)
        #expect(
            firstArgumentType == sema.types.longType,
            "First literal type: \(sema.types.renderType(firstArgumentType ?? sema.types.errorType))"
        )
    }

    // KUU-3789: the list-factory fast path resolves the element type from the
    // explicit type argument but used to leave the bare integer literal typed
    // Int, so the lowering boxed it with kk_box_int and a later Long unbox
    // rejected the IntBox. The literal must be re-inferred against the
    // resolved element type like the set factories already do.
    @Test(arguments: ["mutableListOf", "arrayListOf", "listOfNotNull"])
    func listFactoriesContextualizeBareIntegerLiteralToExplicitLongElementType(factory: String) throws {
        let ctx = try context("""
        fun main() {
            val values = \(factory)<Long>(1)
            println(values[0])
        }
        """, library: false, cache: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sourcePath = try #require(ctx.options.inputs.first)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == factory,
                  let range = ast.arena.exprRange(ExprID(rawValue: Int32(index))),
                  ctx.sourceManager.path(of: range.start.file) == sourcePath
            else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }.first)

        guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else {
            Issue.record("Expected \(factory) call")
            return
        }
        let binding = try #require(sema.bindings.callBinding(for: call))
        let inferredType = try #require(binding.substitutedTypeArguments.first)
        #expect(
            inferredType == sema.types.longType,
            "\(factory) element type: \(sema.types.renderType(inferredType))"
        )
        let firstArgumentType = sema.bindings.exprType(for: arguments[0].expr)
        #expect(
            firstArgumentType == sema.types.longType,
            "\(factory) literal type: \(sema.types.renderType(firstArgumentType ?? sema.types.errorType))"
        )
    }

    // A non-literal Long argument infers the element type and the bare
    // constant widens to it: mutableListOf(1, 1L) is MutableList<Long> with
    // the `1` bound as Long, matching setOf(1, 1L) -> Set<Long>.
    @Test(arguments: ["mutableListOf", "arrayListOf", "listOfNotNull"])
    func listFactoriesInferLongElementTypeFromMixedIntegerLiterals(factory: String) throws {
        let ctx = try context("""
        fun main() {
            val values = \(factory)(1, 1L)
            println(values[0])
        }
        """, library: false, cache: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sourcePath = try #require(ctx.options.inputs.first)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == factory,
                  let range = ast.arena.exprRange(ExprID(rawValue: Int32(index))),
                  ctx.sourceManager.path(of: range.start.file) == sourcePath
            else {
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }.first)

        guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else {
            Issue.record("Expected \(factory) call")
            return
        }
        let binding = try #require(sema.bindings.callBinding(for: call))
        let inferredType = try #require(binding.substitutedTypeArguments.first)
        #expect(
            inferredType == sema.types.longType,
            "\(factory)(1, 1L) element type: \(sema.types.renderType(inferredType))"
        )
        let firstArgumentType = sema.bindings.exprType(for: arguments[0].expr)
        #expect(
            firstArgumentType == sema.types.longType,
            "\(factory)(1, 1L) literal type: \(sema.types.renderType(firstArgumentType ?? sema.types.errorType))"
        )
    }

    @Test
    func mutableMapOfContextualizesIntegerLiteralInsidePairArgument() throws {
        let ctx = try context("""
        fun main() {
            val mb = mutableMapOf<String, Byte>("k" to 127)
            println(mb["k"])
        }
        """, library: false, cache: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let sourcePath = try #require(ctx.options.inputs.first)
        let literal = try #require(firstExprID(in: ast, path: sourcePath, ctx: ctx) { _, expr in
            if case let .intLiteral(value, _) = expr { return value == 127 }
            return false
        })
        #expect(sema.bindings.exprType(for: literal) == sema.types.byteType)
    }

    @Test(arguments: [false, true], [false, true])
    func concreteInputsContextualizeSignedAndUnsignedLiterals(library: Bool, cache: Bool) throws {
        let ctx = try context(sourceFixture("Tests/SharedFixtures/Kotlin/generic_numeric_input_literals.kt"), library: library, cache: cache)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expected = [sema.types.longType, sema.types.longType, sema.types.longType, sema.types.longType,
                        sema.types.byteType, sema.types.shortType, sema.types.ubyteType, sema.types.ushortType,
                        sema.types.ulongType, sema.types.intType, sema.types.uintType]
        let sourcePath = try #require(ctx.options.inputs.first)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "assertEquals",
                  let range = ast.arena.exprRange(ExprID(rawValue: Int32(index))),
                  ctx.sourceManager.path(of: range.start.file) == sourcePath else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == expected.count)
        for (call, type) in zip(calls, expected) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.substitutedTypeArguments == [type])
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map { ctx.interner.resolve($0) } == ["kotlin", "test", "assertEquals"])
            #expect(symbol.flags.contains(.importedLibrary) == library)
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            #expect(signature.typeParameterSymbols.contains { parameter in
                sema.symbols.annotations(for: parameter).contains { $0.annotationFQName == "kotlin.internal.OnlyInputTypes" }
            })
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else { continue }
            for (index, argument) in arguments.enumerated() {
                let isContextualLiteral: Bool
                switch ast.arena.expr(argument.expr) {
                case .intLiteral, .uintLiteral:
                    isContextualLiteral = true
                case let .unaryExpr(op, operand, _) where op == .unaryMinus || op == .unaryPlus:
                    if case .intLiteral = ast.arena.expr(operand) { isContextualLiteral = true }
                    else { isContextualLiteral = false }
                default:
                    isContextualLiteral = false
                }
                if isContextualLiteral {
                    #expect(sema.bindings.exprType(for: argument.expr) == type)
                }
                if let label = argument.label {
                    #expect(binding.parameterMapping[index] == (ctx.interner.resolve(label) == "expected" ? 0 : 1))
                }
            }
        }
        let selection = try #require(firstExprID(in: ast, path: sourcePath, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr, case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(name) == "chooseNumericInput"
        })
        #expect(sema.bindings.callBinding(for: selection)?.substitutedTypeArguments == [sema.types.byteType])
        #expect(sema.bindings.exprType(for: selection) == sema.types.byteType)
    }

    @Test(arguments: [false, true], [false, true])
    func incompatibleTypedInputsBoundsRangesAndSuffixesRemainRejected(library: Bool, cache: Bool) throws {
        let ctx = try context(sourceFixture("Tests/CompilerCoreSemaTests/Fixtures/KotlinxIO/generic_numeric_input_rejections.kt"), library: library, cache: cache)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 10, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, _) = expr, case let .nameRef(name, _) = ast.arena.expr(callee),
                  ["assertEquals", "numericBound"].contains(ctx.interner.resolve(name)),
                  let range = ast.arena.exprRange(ExprID(rawValue: Int32(index))),
                  ctx.sourceManager.path(of: range.start.file) == path else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 10)
        for call in calls { #expect(sema.bindings.callBinding(for: call) == nil) }
    }

    // A user annotation with the same short name is not compiler inference policy.
    // Actual source symbols feed MetadataEncoder in both stdlib modes.
    @Test(arguments: [false, true])
    func sameNameUserMarkerDoesNotRestrictOrSerializeInputTypes(library: Bool) throws {
        let ctx = try context("""
        package markercontrol
        @Target(AnnotationTarget.TYPE_PARAMETER)
        annotation class OnlyInputTypes
        fun <@OnlyInputTypes T> ordinary(value: T, other: T): T = other
        fun use() {
            val intValue: Int = 0
            val longValue: Long = 0L
            ordinary(intValue, longValue)
        }
        """, library: library, cache: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol("markercontrol.ordinary"))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        let parameter = try #require(signature.typeParameterSymbols.first)
        #expect(sema.symbols.annotations(for: parameter).contains {
            $0.annotationFQName == "markercontrol.OnlyInputTypes"
        })
        #expect(!sema.symbols.annotations(for: parameter).contains {
            $0.annotationFQName == "kotlin.internal.OnlyInputTypes"
        })
        let path = try #require(ctx.options.inputs.first)
        let call = try #require(firstExprID(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(name) == "ordinary"
        })
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == function)
        let encoder = MetadataEncoder()
        let record = try #require(encoder.buildRecords(
            symbols: sema.symbols, types: sema.types,
            moduleName: "MarkerProducer", interner: ctx.interner, functionLinkNames: [:]
        ).first { $0.fqName == "markercontrol.ordinary" })
        #expect(record.inputOnlyTypeParameterIndices.isEmpty)
        for encoded in [encoder.serialize([record]), encoder.serializeIndexed([record])] {
            let decoded = try #require(MetadataDecoder().decode(encoded).first)
            #expect(decoded.fqName == record.fqName)
            #expect(decoded.inputOnlyTypeParameterIndices.isEmpty,
                    "Impostor marker must not become genuine policy at import")
        }
    }
}

@Suite
struct GenericSameTypeLongLiteralInferenceTests {
    @Test(arguments: [false, true])
    func longLiteralsAndCallResultsContextualizeOtherIntegerLiterals(useCache: Bool) throws {
        let ctx = try semaContext(
            from: """
        fun <T> eq(a: T, b: T): Boolean = a == b
        fun longResult(): Long = 0L

        fun main() {
            eq(0, 0L)
            eq(0, longResult())
            val value: Long = 0
            eq(0, value)
        }
        """,
            frontendFlags: useCache ? ["sema-cache"] : [],
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let equalityCalls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "eq",
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else {
                return nil
            }
            return id
        }

        #expect(equalityCalls.count == 3)
        for call in equalityCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.substitutedTypeArguments == [sema.types.longType])
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call),
                  let firstArgument = arguments.first
            else {
                Issue.record("Expected eq call with an integer literal argument")
                continue
            }
            #expect(sema.bindings.exprType(for: firstArgument.expr) == sema.types.longType)
        }
    }
}

@Suite
struct GenericSignedIntegerBoundLiteralTests {
    @Test
    func signedIntegerBoundsContextualizeConstantsAndKeepOverloadPriority() throws {
        let ctx = try semaContext(from: """
        fun <T : Byte> byteEcho(v: T): T = v
        fun <T : Short> shortEcho(v: T): T = v
        fun <T : Long> longEcho(v: T): T = v
        fun <T : Byte?> nullableEcho(v: T): T = v
        fun <T> identity(v: T): T = v
        fun <T : UByte> ubyteEcho(v: T): T = v
        fun <T : UShort> ushortEcho(v: T): T = v
        fun pick(v: Int): Int = 1
        fun <T : Byte> pick(v: T): String = "generic"
        fun use() {
            val b: Byte = byteEcho(127)
            val min: Byte = byteEcho(-128)
            val s: Short = shortEcho(32767)
            val l: Long = longEcho(1)
            val n: Byte? = nullableEcho(1)
            val i: Int = identity(1)
            val chosen: Int = pick(1)
            val ub: UByte = ubyteEcho(1u)
            val us: UShort = ushortEcho(1u)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func signedBoundLiteralAdaptationKeepsRangeAndTypeBoundaries() throws {
        let ctx = try semaContext(from: """
        fun <T : Byte> byteEcho(v: T): T = v
        fun <T : Short> shortEcho(v: T): T = v
        fun <T : UByte> unsignedEcho(v: T): T = v
        fun <T : Float> floatEcho(v: T): T = v
        fun badByteUpper() { byteEcho(128) }
        fun badByteLower() { byteEcho(-129) }
        fun badShort() { shortEcho(32768) }
        fun badVariable(v: Int) { byteEcho(v) }
        fun badUnsigned() { byteEcho(1u) }
        fun badLongSuffix() { byteEcho(1L) }
        fun badExplicit() { byteEcho<Int>(1) }
        fun badFloating() { floatEcho(1) }
        fun badSignedToUnsigned() { unsignedEcho(1) }
        """, expecting: [.error(count: 9)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.count == 9,
                "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct GenericUnsignedUpperBoundLiteralInferenceTests {
    private func sourceFixture(_ relativePath: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent(relativePath))
    }

    private func calls(named names: Set<String>, ast: ASTModule, ctx: CompilationContext) -> [(String, ExprID)] {
        ast.arena.exprs.enumerated().compactMap { index, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return nil }
            let resolvedName = ctx.interner.resolve(name)
            guard names.contains(resolvedName) else { return nil }
            return (resolvedName, ExprID(rawValue: Int32(index)))
        }
    }

    @Test
    func unsignedLiteralUsesTheOnlyUnsignedPrimitiveUpperBound() throws {
        let source = try sourceFixture("Tests/SharedFixtures/Kotlin/kuu_2462_generic_unsigned_upper_bound.kt")
        try #require(FileFingerprint.sha256Hex(source)
                     == "081298d6e0a89d16722c41906cb59ba4940e03aed9f1de95d8b59f5540637396")
        let ctx = try semaContext(from: String(decoding: source, as: UTF8.self), includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let resolvedCalls = calls(named: ["asUByte", "asUShort"], ast: ast, ctx: ctx)
        #expect(resolvedCalls.map(\.0) == ["asUByte", "asUShort"])
        for ((name, call), expectedType) in zip(
            resolvedCalls,
            [sema.types.ubyteType, sema.types.ushortType]
        ) {
            let binding = try #require(sema.bindings.callBinding(for: call), "Missing binding for \(name)")
            #expect(binding.substitutedTypeArguments == [expectedType])
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call),
                  let argument = arguments.first
            else {
                Issue.record("Expected one literal argument for \(name)")
                continue
            }
            #expect(sema.bindings.exprType(for: argument.expr) == expectedType)
        }
    }

    @Test
    func existingUnsignedLiteralContextsRemainValid() throws {
        let source = try sourceFixture(
            "Tests/SharedFixtures/Kotlin/kuu_2462_generic_unsigned_upper_bound_positive_controls.kt"
        )
        try #require(FileFingerprint.sha256Hex(source)
                     == "e32a333f7225b1e8ead1e3b1f8b907fa063210634ba9ec1cef54cba11a740ef9")
        let ctx = try semaContext(from: String(decoding: source, as: UTF8.self), includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = ["explicitUByte", "explicitUShort", "inferredUInt", "concreteUByte"]
        let resolvedCalls = calls(named: Set(names), ast: ast, ctx: ctx)
        #expect(resolvedCalls.map(\.0) == names)
        let expectedTypes: [TypeID?] = [
            sema.types.ubyteType, sema.types.ushortType, sema.types.uintType, nil
        ]
        for ((name, call), expectedType) in zip(resolvedCalls, expectedTypes) {
            let binding = try #require(sema.bindings.callBinding(for: call), "Missing binding for \(name)")
            if let expectedType {
                #expect(binding.substitutedTypeArguments == [expectedType])
            } else {
                #expect(binding.substitutedTypeArguments.isEmpty)
            }
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call),
                  let argument = arguments.first
            else {
                Issue.record("Expected one literal argument for \(name)")
                continue
            }
            let expectedArgumentType: TypeID = switch name {
            case "explicitUByte", "concreteUByte": sema.types.ubyteType
            case "explicitUShort": sema.types.ushortType
            default: sema.types.uintType
            }
            #expect(sema.bindings.exprType(for: argument.expr) == expectedArgumentType)
        }
    }

    @Test
    func typedUIntAndOutOfRangeLiteralsRemainRejected() throws {
        let source = """
        fun <T : UByte> asUByte(value: T): String = "OK"
        fun <T : UShort> asUShort(value: T): String = "OK"

        fun wrongTypedValue(): String {
            val raw: UInt = 1u
            return asUByte(raw)
        }

        fun wrongUByteRange(): String = asUByte(256u)
        fun wrongUShortRange(): String = asUShort(65536u)
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 3)], includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 3, "\(errors)")
    }
}

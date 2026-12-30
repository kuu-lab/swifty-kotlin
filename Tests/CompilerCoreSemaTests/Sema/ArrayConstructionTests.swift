@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayConstructorResolutionTests {
    @Test
    func initializerConstructorResolvesToBundledSource() throws {
        let ctx = try semaContext(from: """
        fun make(): Array<Int> = Array(3) { it * 2 }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Expected Array initializer to resolve: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstArrayCall(in: ast, ctx: ctx, argumentCount: 2))
        let chosen = try #require(
            sema.bindings.callBinding(for: call)?.chosenCallee,
            "Expected Array(size, init) to bind a source declaration"
        )
        let symbol = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))

        #expect(symbol.kind == .function)
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
        #expect(sema.symbols.externalLinkName(for: chosen) == nil)
        #expect(signature.parameterTypes.count == 2)
        #expect(signature.typeParameterSymbols.count == 1)
        let resultType = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(arrayType) = sema.types.kind(of: resultType) else {
            Issue.record("Expected a generic Array result from the source declaration")
            return
        }
        #expect(sema.symbols.symbol(arrayType.classSymbol)?.fqName == ["kotlin", "Array"].map(ctx.interner.intern))
        #expect(arrayType.args == [.invariant(sema.types.intType)])
    }

    @Test
    func sizeOnlyConstructorUsesCheckedCompilerAllocation() throws {
        let ctx = try semaContext(from: """
        fun make(): Array<String?> = Array(2)
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Expected Array(size) to resolve: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstArrayCall(in: ast, ctx: ctx, argumentCount: 1))

        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == nil)
        #expect(sema.bindings.stdlibSpecialCallKind(for: call) == .arrayConstructor)
        let resultType = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(arrayType) = sema.types.kind(of: resultType) else {
            Issue.record("Expected a contextual generic Array result")
            return
        }
        #expect(sema.symbols.symbol(arrayType.classSymbol)?.fqName == ["kotlin", "Array"].map(ctx.interner.intern))
        #expect(arrayType.args == [.invariant(sema.types.makeNullable(sema.types.stringType))])
    }

    @Test
    func sizeOnlyPrimitiveArraysResolveLastToTheirElementTypeFromSource() throws {
        try assertSizeOnlyPrimitiveArraysResolveLastToTheirElementType(useArtifact: false)
    }

    @Test
    func sizeOnlyPrimitiveArraysResolveLastToTheirElementTypeFromArtifact() throws {
        try assertSizeOnlyPrimitiveArraysResolveLastToTheirElementType(useArtifact: true)
    }

    private func assertSizeOnlyPrimitiveArraysResolveLastToTheirElementType(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
        }
        let ctx = makeContextFromSource("""
        fun lastBoolean(size: Int): Boolean {
            val valuesBoolean = BooleanArray(size + 1)
            return valuesBoolean.last()
        }
        fun lastByte(size: Int): Byte {
            val valuesByte = ByteArray(size + 1)
            return valuesByte.last()
        }
        fun lastShort(size: Int): Short {
            val valuesShort = ShortArray(size + 1)
            return valuesShort.last()
        }
        fun lastInt(size: Int): Int {
            val valuesInt = IntArray(size + 1)
            return valuesInt.last()
        }
        fun lastLong(size: Int): Long {
            val valuesLong = LongArray(size + 1)
            return valuesLong.last()
        }
        fun lastFloat(size: Int): Float {
            val valuesFloat = FloatArray(size + 1)
            return valuesFloat.last()
        }
        fun lastDouble(size: Int): Double {
            val valuesDouble = DoubleArray(size + 1)
            return valuesDouble.last()
        }
        fun lastChar(size: Int): Char {
            val valuesChar = CharArray(size + 1)
            return valuesChar.last()
        }
        fun preservedArrayPaths(size: Int): Double {
            val values = DoubleArray(size + 1)
            val initialized = DoubleArray(size + 1) { it.toDouble() }
            return values.first() + (values.lastOrNull() ?: 0.0) + values[0] + values.map { it }.size.toDouble() +
                initialized.last() + IntArray(size + 1).last().toDouble()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        #expect((ctx.options.stdlibLibraryPath != nil) == useArtifact)
        do {
            try runSema(ctx)
        } catch {
        }

        #expect(
            !ctx.diagnostics.hasError,
            "Expected size-only primitive-array last() calls to resolve: \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let lastName = ctx.interner.intern("last")
        let cases: [(arrayName: String, receiverName: String, elementType: TypeID)] = [
            ("BooleanArray", "valuesBoolean", sema.types.booleanType),
            ("ByteArray", "valuesByte", sema.types.byteType),
            ("ShortArray", "valuesShort", sema.types.shortType),
            ("IntArray", "valuesInt", sema.types.intType),
            ("LongArray", "valuesLong", sema.types.longType),
            ("FloatArray", "valuesFloat", sema.types.floatType),
            ("DoubleArray", "valuesDouble", sema.types.doubleType),
            ("CharArray", "valuesChar", sema.types.charType),
        ]

        for testCase in cases {
            let receiverName = ctx.interner.intern(testCase.receiverName)
            let callExpr = try #require(firstExprID(in: ast) { _, expr in
                guard case let .memberCall(receiver, callee, _, arguments, range) = expr,
                      callee == lastName,
                      arguments.isEmpty,
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      case let .nameRef(name, _) = ast.arena.expr(receiver)
                else {
                    return false
                }
                return name == receiverName
            }, "Expected \(testCase.arrayName).last() call")
            let chosenCallee = try #require(
                sema.bindings.callBinding(for: callExpr)?.chosenCallee,
                "Expected \(testCase.arrayName).last() to bind its specialized source overload"
            )
            let signature = try #require(sema.symbols.functionSignature(for: chosenCallee))
            let receiverType = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiverType),
                  let receiverSymbol = sema.symbols.symbol(receiverClass.classSymbol)
            else {
                Issue.record("Expected \(testCase.arrayName).last() to have a nominal receiver type")
                continue
            }

            #expect(ctx.interner.resolve(receiverSymbol.name) == testCase.arrayName)
            #expect(sema.symbols.symbol(chosenCallee)?.fqName.map(ctx.interner.resolve) == [
                "kotlin", "collections", "last",
            ])
            #expect(signature.returnType == testCase.elementType)
            #expect(sema.bindings.exprType(for: callExpr) == testCase.elementType)
            #expect(sema.symbols.isSourceBackedSymbol(chosenCallee))
        }
    }

    private func firstArrayCall(
        in ast: ASTModule,
        ctx: CompilationContext,
        argumentCount: Int
    ) -> ExprID? {
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, _) = ast.arena.expr(exprID),
                  args.count == argumentCount,
                  let range = ast.arena.exprRange(exprID),
                  !ctx.sourceManager.path(of: range.start.file).hasPrefix("__bundled_"),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == KnownCompilerNames(interner: ctx.interner).array
            else {
                continue
            }
            return exprID
        }
        return nil
    }
}

@Suite
struct ArrayEraseHeuristicNegativeTests {

    @Test
    func testArrayEraseHeuristics() throws {
        let sources: [String] = [
            """
            fun noop() {}
            """,
            """
            package sample1

                    fun test(values: List<String>) {
                        values.mapIndexed { index, item -> item.length }
                    }

            """,
            """
            package sample2

                    fun test(values: List<String>) {
                        values.flatMap { listOf(it) }
                    }

            """,
            """
            package sample3

                    fun test(values: List<String>) {
                        values.associate { it to it.length }
                    }

            """,
            """
            package sample4

                    fun test(values: List<String>) {
                        values.associateBy { it.first() }
                    }

            """,
            """
            package sample5

                    fun test(values: List<String>) {
                        values.associateWith { it.length }
                    }

            """,
            """
            package sample6

                    fun test(values: List<String>) {
                        values.groupBy { it.length }
                    }

            """,
            """
            package sample7

                    fun test(values: List<String>) {
                        values.partition { it.length > 3 }
                    }

            """,
            """
            package sample8

                    fun test() {
                        val x = listOf(1, 2, 3)
                        x.contains(2)
                    }

            """,
        ]

        let ctx = try semaContext(from: sources, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        _ = (sema, interner)

        do {
            let sema = try #require(ctx.sema)
            let collectionsFQ: [InternedString] = [
                interner.intern("kotlin"),
                interner.intern("collections"),
            ]
            let mapIndexedSource = sema.symbols.lookup(
                fqName: collectionsFQ + [interner.intern("mapIndexed")]
            )
            #expect(
                mapIndexedSource != nil,
                "Expected bundled source 'mapIndexed' to be registered"
            )
            if let mapIndexedSource {
                let symbol = try #require(sema.symbols.symbol(mapIndexedSource))
                #expect(!symbol.flags.contains(.synthetic), "mapIndexed must be a real bundled source declaration")
            }

            let partitionSymbolID = sema.symbols.lookup(
                fqName: collectionsFQ + [interner.intern("partition")]
            )
            #expect(
                partitionSymbolID != nil,
                "Expected bundled source 'partition' to be registered"
            )
            if let partitionSymbolID {
                let symbol = try #require(sema.symbols.symbol(partitionSymbolID))
                #expect(!symbol.flags.contains(.synthetic), "partition must be a real bundled source declaration")
            }
        }

        do {
            let samplePath = ctx.inputPath(1)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(2)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(3)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(4)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(5)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(6)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(7)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
        }

        do {
            let samplePath = ctx.inputPath(8)
            _ = samplePath
            #expect(
                    !diagnosticsForPath(samplePath, in: ctx).contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected no KSWIFTK-TYPE-0001 diagnostic for this source, got: \(diagnosticsForPath(samplePath, in: ctx))"
                )
            assertNoDiagnostic("KSWIFTK-SEMA-VAR-OUT", in: ctx)
        }
    }
}

@Suite
struct ArrayFillRangeTests {
    private func context(_ source: String, useStdlibLibrary: Bool) -> CompilationContext {
        if useStdlibLibrary { TestStdlibCache.shared.prepare() }
        return makeContextFromSource(
            source,
            emit: useStdlibLibrary ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useStdlibLibrary
        )
    }

    @Test
    func rangeDefaultsAndProjectionBoundaries() throws {
        let source = """
        fun clear(xs: Array<Any?>) { xs.fill(null, 1, 2) }
        fun defaults(xs: Array<String>) {
            xs.fill("x")
            xs.fill(element = "x", toIndex = 1)
            xs.fill("x", fromIndex = 1)
            xs.fill(toIndex = 2, element = "x", fromIndex = 1)
        }
        fun contra(xs: Array<in String>) { xs.fill("a"); xs.fill("b", 0, 1) }
        fun contraNullable(xs: Array<in String?>) { xs.fill(null) }
        fun safe(xs: Array<String>?) { xs?.fill("a") }
        fun safeContra(xs: Array<in String?>?) { xs?.fill(null) }
        fun bottom(xs: Array<out String>) { xs.fill(error("unreachable")) }
        fun bottomStar(xs: Array<*>) { xs.fill(error("unreachable")) }
        fun bottomSafe(xs: Array<out String>?) { xs?.fill(error("unreachable")) }
        fun lexical(xs: Array<out String>): String {
            fun Array<out String>.fill(element: String): String = element
            return xs.fill("a")
        }
        fun main() {}
        fun badElement(xs: Array<String>) { xs.fill(1, 0, 1) }
        fun badProjection(xs: Array<out String>) { xs.fill("x", 0, 1) }
        fun badStar(xs: Array<*>) { xs.fill(null, 0, 1) }
        fun badDefault(xs: Array<out String>) { xs.fill("x") }
        fun badNullable(xs: Array<out String?>) { xs.fill(null, 0, 1) }
        fun badContraNull(xs: Array<in String>) { xs.fill(null) }
        fun badContraNullable(xs: Array<in String>, value: String?) { xs.fill(value) }
        fun badNamed(xs: Array<String>) { xs.fill(value = "x") }
        fun badSafeOut(xs: Array<out String>?) { xs?.fill("x") }
        fun badSafeStar(xs: Array<*>?) { xs?.fill(null) }
        """
        let ctx = context(source, useStdlibLibrary: false)
        try runSema(ctx)
        let expectedErrors = Set(source.split(separator: "\n").enumerated().compactMap { index, line in
            line.hasPrefix("fun bad") ? index + 1 : nil
        })
        let errorLines = Set(ctx.diagnostics.diagnostics.compactMap { diagnostic -> Int? in
            guard diagnostic.severity == .error, let range = diagnostic.primaryRange else { return nil }
            return ctx.sourceManager.lineColumn(of: range.start).line
        })
        #expect(errorLines == expectedErrors)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let firstBad = try #require(expectedErrors.min())
        let fill = ctx.interner.intern("fill")
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx), let expr = ast.arena.expr(id),
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.lineColumn(of: range.start).line < firstBad
            else { return nil }
            switch expr {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == fill ? id : nil
            default:
                return nil
            }
        }
        #expect(calls.count == 14)
        var bundledCount = 0
        var lexicalCount = 0
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if signature.returnType == sema.types.stringType {
                lexicalCount += 1
                #expect(signature.parameterTypes == [sema.types.stringType])
                continue
            }
            bundledCount += 1
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let file = try #require(sema.symbols.sourceFileID(for: binding.chosenCallee))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(signature.returnType == sema.types.unitType)
            #expect(signature.valueParameterSymbols.compactMap {
                sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) }
            } == ["element", "fromIndex", "toIndex"])
        }
        #expect(bundledCount == 13)
        #expect(lexicalCount == 1)
    }

    @Test
    func userExtensionOnProjectedArrayKeepsPriority() throws {
        let source = """
        fun Array<out String>.fill(element: String, fromIndex: Int, toIndex: Int): String = "user"
        fun main() {
            val xs: Array<out String> = arrayOf("a")
            val result: String = xs.fill("x", 0, 1)
        }
        """
        for prefix in ["", "package kotlin.collections\n"] {
            let ctx = context(prefix + source, useStdlibLibrary: true)
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            #expect(errors.isEmpty, "\(errors)")
        }
    }
}

@Suite
struct ArrayClassReferenceTests {
    private let classifiers = """
    package kotlin
    class Array<T>
    class List<T>
    class Pair<A, B>
    class Plain
    """

    @Test(arguments: [
        "Array<Int>", "kotlin.Array<String>", "Array<Array<String>>", "Array<out Int>", "Array<Int?>",
        "Array<Array<in Plain?>>", "Array<Array<String>?>", "Array<Unit>",
    ])
    func concreteArrayClassLiteralResolves(receiver: String) throws {
        let ctx = try semaContext(from: classifiers + "\nfun literal() = \(receiver)::class", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ref = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx), case .callableRef = expr else { return false }
            return true
        })
        let target = try #require(sema.bindings.classRefTargetType(for: ref))
        let owner = try #require(resolveClassType(target, sema: sema))
        let symbol = try #require(sema.symbols.symbol(owner.classSymbol))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
        #expect(owner.args.count == 1)
        let result = try #require(sema.bindings.exprType(for: ref))
        #expect(result == sema.types.makeKClassType(argument: target))
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
    }

    @Test(arguments: [
        "List<Int>", "Array<*>", "Array<Int, String>", "Array<List<Int>>",
        "Array<Pair<Int, Int>>", "Array<(Int) -> String>", "Array<Int>?", "Array<Int>? ",
    ])
    func invalidTypeArgumentsRemainRejected(receiver: String) throws {
        let ctx = try semaContext(from: classifiers + "\nfun literal() = \(receiver)::class", expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["Array<T>", "Array<Array<out T?>>"])
    func reifiedArrayElementResolves(receiver: String) throws {
        _ = try semaContext(
            from: classifiers + "\ninline fun <reified T> literal() = \(receiver)::class",
            includeStdlib: false
        )
    }

    @Test(arguments: ["Array<Array<*>>", "Array<Array<T?>>", "Array<Nothing>", "Array<Unit?>"])
    func nonConcreteElementReportsClassLiteralDiagnostic(receiver: String) throws {
        _ = try semaContext(
            from: classifiers + "\nfun <T> literal() = \(receiver)::class",
            expecting: [.error("KSWIFTK-SEMA-0022", containing: "Only concrete Array types")],
            includeStdlib: false
        )
    }

    @Test func nonReifiedArrayElementIsRejected() throws {
        let ctx = try semaContext(from: classifiers + "\nfun <T> literal() = Array<T>::class", expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}

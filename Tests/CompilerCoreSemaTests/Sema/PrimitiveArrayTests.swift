@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct PrimitiveArrayConstructorCallableReferenceTests {
    @Test
    func genericUpcastPreservesSizeConstructorReferenceType() throws {
        let arrayNames = [
            "BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
            "LongArray", "ShortArray", "UByteArray", "UIntArray", "ULongArray", "UShortArray",
        ]
        let factories = arrayNames.map { arrayName in
            "fun make\(arrayName)(): \(arrayName) = upcast<(Int) -> \(arrayName)>(::\(arrayName))(10)"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: """
        private fun <T> upcast(value: T): T = value
        \(factories)
        """, includeStdlib: true)

        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[0]))
        let sourceErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.primaryRange?.start.file == file
        }
        #expect(sourceErrors.isEmpty, "Unexpected diagnostics: \(sourceErrors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> (id: ExprID, name: String, offset: Int)? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id), range.start.file == file,
                  case let .callableRef(_, member, _)? = ast.arena.expr(id)
            else {
                return nil
            }
            return (id, ctx.interner.resolve(member), range.start.offset)
        }.sorted { $0.offset < $1.offset }
        #expect(references.map(\.name) == arrayNames)

        for reference in references {
            let arraySymbol = try #require(sema.symbols.lookup(fqName: [
                ctx.interner.intern("kotlin"), ctx.interner.intern(reference.name),
            ]))
            guard let type = sema.bindings.exprType(for: reference.id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else {
                Issue.record("Expected a function type for ::\(reference.name).")
                continue
            }
            #expect(function.params == [sema.types.intType])
            guard case let .classType(returnType) = sema.types.kind(of: function.returnType) else {
                Issue.record("Expected ::\(reference.name) to return its primitive-array class.")
                continue
            }
            #expect(returnType.classSymbol == arraySymbol)

            guard let chosenCallee = sema.bindings.identifierSymbol(for: reference.id) else {
                Issue.record("Missing callable-reference target for ::\(reference.name).")
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: chosenCallee))
            #expect(signature.parameterTypes == [sema.types.intType])
            #expect(signature.returnType == function.returnType)
        }
    }
}

@Suite
struct PrimitiveArrayPlusTests {
    @Test func allPrimitiveArrayPlusOverloadsResolve() throws {
        let source = ["Byte", "Short", "Int", "Long", "Float", "Double", "Char", "Boolean"].map { type in
            """
            fun plus\(type)(array: \(type)Array, element: \(type), other: \(type)Array, collection: Collection<\(type)>): \(type)Array {
                val withElement: \(type)Array = array + element
                val withArray: \(type)Array = array + other
                val withCollection: \(type)Array = array + collection
                val explicitElement: \(type)Array = array.plus(element)
                val explicitArray: \(type)Array = array.plus(other)
                val explicitCollection: \(type)Array = array.plus(collection)
                return withElement
            }
            """
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected all primitive array plus overloads to type-check, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}

@Suite
struct PrimitiveArraySumByTests {
    private func context(_ source: String, useStdlibLibrary: Bool) -> CompilationContext {
        if useStdlibLibrary {
            TestStdlibCache.shared.prepare()
        }
        let ctx = makeContextFromSource(
            source,
            emit: useStdlibLibrary ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useStdlibLibrary
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == useStdlibLibrary)
        return ctx
    }

    @Test
    func sumByResolvesForEveryPrimitiveArray() throws {
        let ctx = context("""
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            booleanArrayOf(true, false).sumBy { if (it) 1 else 0 }
            byteArrayOf(1, 2, 3).sumBy { it.toInt() }
            shortArrayOf(1, 2, 3).sumBy { it.toInt() }
            intArrayOf(1, 2, 3).sumBy { it }
            longArrayOf(1L, 2L, 3L).sumBy { it.toInt() }
            floatArrayOf(1f, 2f, 3f).sumBy { it.toInt() }
            doubleArrayOf(1.0, 2.0, 3.0).sumBy { it.toInt() }
            charArrayOf('A', 'B').sumBy { it.code }
            ubyteArrayOf(1.toUByte(), 2.toUByte()).sumBy { it.toUInt() }
            ushortArrayOf(1.toUShort(), 2.toUShort()).sumBy { it.toUInt() }
            uintArrayOf(1u, 2u).sumBy { it }
            ulongArrayOf(1uL, 2uL).sumBy { it.toUInt() }
            arrayOf(1, 2).sumBy { it }
        }
        """, useStdlibLibrary: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumBy", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let expectedReceiverNames = [
            "BooleanArray", "ByteArray", "ShortArray", "IntArray",
            "LongArray", "FloatArray", "DoubleArray", "CharArray",
            "UByteArray", "UShortArray", "UIntArray", "ULongArray",
            "Array",
        ]
        #expect(calls.count == expectedReceiverNames.count)

        for (call, expectedName) in zip(calls, expectedReceiverNames) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard let receiverSymbol = driverClassSymbol(receiver, sema: sema),
                  let receiverInfo = sema.symbols.symbol(receiverSymbol)
            else {
                Issue.record("Expected a nominal array receiver")
                continue
            }
            #expect(ctx.interner.resolve(receiverInfo.name) == expectedName)
        }
    }

    @Test
    func sumByDoubleResolvesForEveryPrimitiveArray() throws {
        let ctx = context("""
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            booleanArrayOf(true, false).sumByDouble { if (it) 1.0 else 0.0 }
            byteArrayOf(1, 2, 3).sumByDouble { it.toDouble() }
            shortArrayOf(1, 2, 3).sumByDouble { it.toDouble() }
            intArrayOf(1, 2, 3).sumByDouble { it.toDouble() }
            longArrayOf(1L, 2L, 3L).sumByDouble { it.toDouble() }
            floatArrayOf(1f, 2f, 3f).sumByDouble { it.toDouble() }
            doubleArrayOf(1.0, 2.0, 3.0).sumByDouble { it }
            charArrayOf('A', 'B').sumByDouble { it.code.toDouble() }
            ubyteArrayOf(1.toUByte(), 2.toUByte()).sumByDouble { it.toDouble() }
            ushortArrayOf(1.toUShort(), 2.toUShort()).sumByDouble { it.toDouble() }
            uintArrayOf(1u, 2u).sumByDouble { it.toDouble() }
            ulongArrayOf(1uL, 2uL).sumByDouble { it.toDouble() }
            arrayOf(1, 2).sumByDouble { it.toDouble() }
        }
        """, useStdlibLibrary: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumByDouble", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 13)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    private func driverClassSymbol(_ type: TypeID, sema: SemaModule) -> SymbolID? {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)) else {
            return nil
        }
        return classType.classSymbol
    }
}

@Suite
struct PrimitiveArraySumOfTests {
    private func context(_ source: String, useStdlibLibrary: Bool) -> CompilationContext {
        if useStdlibLibrary {
            TestStdlibCache.shared.prepare()
        }
        let ctx = makeContextFromSource(
            source,
            emit: useStdlibLibrary ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useStdlibLibrary
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == useStdlibLibrary)
        return ctx
    }

    @Test
    func sumOfResolvesForEveryPrimitiveArray() throws {
        let ctx = context("""
        fun main() {
            booleanArrayOf(true, false).sumOf { if (it) 1 else 0 }
            byteArrayOf(1, 2, 3).sumOf { it.toInt() }
            shortArrayOf(1, 2, 3).sumOf { it.toInt() }
            intArrayOf(1, 2, 3).sumOf { it }
            longArrayOf(1L, 2L, 3L).sumOf { it }
            floatArrayOf(1f, 2f, 3f).sumOf { it.toDouble() }
            doubleArrayOf(1.0, 2.0, 3.0).sumOf { it }
            charArrayOf('A', 'B').sumOf { it.code }
        }
        """, useStdlibLibrary: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let expectedReceiverNames = [
            "BooleanArray", "ByteArray", "ShortArray", "IntArray",
            "LongArray", "FloatArray", "DoubleArray", "CharArray",
        ]
        #expect(calls.count == expectedReceiverNames.count)

        for (call, expectedName) in zip(calls, expectedReceiverNames) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard let receiverSymbol = driverClassSymbol(receiver, sema: sema),
                  let receiverInfo = sema.symbols.symbol(receiverSymbol)
            else {
                Issue.record("Expected a nominal primitive-array receiver")
                continue
            }
            #expect(ctx.interner.resolve(receiverInfo.name) == expectedName)
        }
    }

    private func driverClassSymbol(_ type: TypeID, sema: SemaModule) -> SymbolID? {
        guard case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(type)) else {
            return nil
        }
        return classType.classSymbol
    }
}

@Suite
struct PrimitiveVarargContainsTests {
    @Test
    func primitiveVarargContainsResolvesToBundledSource() throws {
        let source = ["Boolean", "Byte", "Char", "Int", "Long", "Short"].map { type in
            "fun probe\(type)(vararg xs: \(type)) = xs.contains(xs[0])"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  name == KnownCompilerNames(interner: ctx.interner).contains,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "contains"])
            count += 1
        }
        #expect(count == 6)
    }

    @Test
    func floatingArrayContainsReportsSemaError() throws {
        let ctx = try semaContext(
            from: """
        fun probeFloats(vararg xs: Float) = xs.contains(xs[0])
        fun probeDoubles(vararg xs: Double) = xs.contains(xs[0])
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        let rejectionCodes: Set<String> = ["KSWIFTK-SEMA-0024", "KSWIFTK-TYPE-0001"]
        #expect(ctx.diagnostics.hasError)
        #expect(
            ctx.diagnostics.diagnostics.filter { rejectionCodes.contains($0.code) }.count == 2,
            "Expected both floating-array calls to be rejected: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func userPrimitiveArrayContainsExtensionTakesPrecedence() throws {
        let ctx = try semaContext(
            from: """
        fun IntArray.contains(element: Int): Boolean = false
        fun DoubleArray.contains(element: Double): Boolean = this.size > 0
        fun probeInts(vararg xs: Int) = xs.contains(1)
        fun probeDoubles(vararg xs: Double) = xs.contains(1.0)
        """,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  name == KnownCompilerNames(interner: ctx.interner).contains,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["contains"])
            count += 1
        }
        #expect(count == 2)
    }
}

@Suite
struct UncheckedArrayViewIntegerLiteralAssignmentTests {
    @Test
    func directUncheckedArrayViewPreservesJvmIntegerLiteralAdaptation() throws {
        let ctx = try semaContext(from: """
        fun widen(values: Array<Long>): Array<Any?> = values as Array<Any?>
        fun assign(
            bytes: Array<Byte>, shorts: Array<Short>, ints: Array<Int>, longs: Array<Long>,
            floats: Array<Float>, doubles: Array<Double>
        ) {
            (bytes as Array<Any?>)[0] = 7
            (shorts as Array<Any?>)[0] = 7
            (ints as Array<Any?>)[0] = 7
            (longs as Array<Any?>)[0] = 7
            (floats as Array<Any?>)[0] = 7
            (doubles as Array<Any?>)[0] = 7
            (bytes as Array<Any?>)[0] = 7L
            widen(longs)[0] = 7
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let contextualAssignments: [(String, TypeID)] = [
            ("bytes", sema.types.byteType),
            ("shorts", sema.types.shortType),
            ("ints", sema.types.intType),
            ("longs", sema.types.longType),
        ]
        for (name, expectedType) in contextualAssignments {
            let value = try assignedValue(
                throughCastOf: name,
                whereValueIsLongLiteral: false,
                ast: ast,
                ctx: ctx
            )
            #expect(sema.bindings.exprType(for: value) == expectedType)
        }

        for name in ["floats", "doubles"] {
            let value = try assignedValue(
                throughCastOf: name,
                whereValueIsLongLiteral: false,
                ast: ast,
                ctx: ctx
            )
            #expect(sema.bindings.exprType(for: value) == sema.types.intType)
        }

        let suffixedValue = try assignedValue(
            throughCastOf: "bytes",
            whereValueIsLongLiteral: true,
            ast: ast,
            ctx: ctx
        )
        #expect(sema.bindings.exprType(for: suffixedValue) == sema.types.longType)

        // The direct casts above match first; the function-boundary case is
        // identified by its call receiver after excluding explicit casts.
        let nonCastAssignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAssign(receiver, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return false }
            if case .asCast = ast.arena.expr(receiver) { return false }
            return true
        })
        guard case let .indexedAssign(_, _, boundaryValue, _) = ast.arena.expr(nonCastAssignment) else {
            Issue.record("Expected the function-boundary indexed assignment")
            return
        }
        #expect(sema.bindings.exprType(for: boundaryValue) == sema.types.intType)
    }

    private func assignedValue(
        throughCastOf variableName: String,
        whereValueIsLongLiteral expectedLongLiteral: Bool,
        ast: ASTModule,
        ctx: CompilationContext
    ) throws -> ExprID {
        let variable = ctx.interner.intern(variableName)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .indexedAssign(receiver, _, value, range) = expr,
                  case let .asCast(operand, _, _, _) = ast.arena.expr(receiver),
                  case let .nameRef(name, _) = ast.arena.expr(operand),
                  name == variable,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                return false
            }
            if expectedLongLiteral {
                if case .longLiteral = ast.arena.expr(value) { return true }
                return false
            }
            if case .intLiteral = ast.arena.expr(value) { return true }
            return false
        })
        guard case let .indexedAssign(_, _, value, _) = ast.arena.expr(assignment) else {
            Issue.record("Expected indexed assignment")
            return assignment
        }
        return value
    }
}

@Suite
struct PrimitiveArrayDeclaredFoldTests {
    @Test
    func doubleArrayFoldsInferPrimitiveAccumulatorsFromDeclaredOperations() throws {
        let context = try semaContext(from: """
            fun plain(values: DoubleArray): Double =
                values.fold(0.5) { acc, element -> acc + element }
            fun indexed(values: DoubleArray): Double =
                values.foldIndexed(0.5) { index, acc, element -> acc + element + index }
            """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var seen: Set<String> = []
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, args, range) = expr,
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let spelling = context.interner.resolve(name)
            guard spelling == "fold" || spelling == "foldIndexed" else { continue }
            let id = ExprID(rawValue: Int32(index))
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName.map(context.interner.resolve) == ["kotlin", "collections", spelling])
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(sema.bindings.exprType(for: id) == sema.types.doubleType)
            try #require(args.count == 2)
            let lambdaType = try #require(sema.bindings.exprType(for: args[1].expr))
            guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                Issue.record("The declared callback lost its function type")
                continue
            }
            #expect(function.returnType == sema.types.doubleType)
            #expect(function.params == (spelling == "fold"
                ? [sema.types.doubleType, sema.types.doubleType]
                : [sema.types.intType, sema.types.doubleType, sema.types.doubleType]))
            seen.insert(spelling)
        }
        #expect(seen == ["fold", "foldIndexed"])
    }
}

@Suite
struct PrimitiveArrayElementClassificationTests {
    @Test
    func classifiesEveryPrimitiveArrayWithoutBundledStdlib() throws {
        let ctx = try semaContext(from: "fun marker() {}", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        let types = sema.types
        let expected: [(String, TypeID)] = [
            ("IntArray", types.intType),
            ("LongArray", types.longType),
            ("ShortArray", types.intType),
            ("ByteArray", types.intType),
            ("UByteArray", types.ubyteType),
            ("UShortArray", types.ushortType),
            ("UIntArray", types.uintType),
            ("ULongArray", types.ulongType),
            ("DoubleArray", types.doubleType),
            ("FloatArray", types.floatType),
            ("BooleanArray", types.booleanType),
            ("CharArray", types.charType),
        ]
        for (name, element) in expected {
            #expect(classifier.primitiveArrayElementType(className: ctx.interner.intern(name)) == element)
        }
        for name in ["Array", "List", "String", "UnknownArray", ""] {
            #expect(classifier.primitiveArrayElementType(className: ctx.interner.intern(name)) == nil)
        }
    }

    @Test
    func annotationArrayLiteralSelectsPrimitiveFactoryWithoutBundledStdlib() throws {
        _ = try semaContext(from: ["""
            package kotlin
            fun intArrayOf(vararg elements: Int): IntArray = elements
            """, """
            annotation class Tag(val numbers: IntArray)
            @Tag([1, 2]) class Tagged
            """], includeStdlib: false)
    }

    @Test
    func primitiveArrayContainsFallbackWithoutBundledStdlib() throws {
        _ = try semaContext(from: """
            fun hasInt(value: Int, values: IntArray): Boolean = value in values
            fun hasChar(value: Char, values: CharArray): Boolean = value in values
            """, includeStdlib: false)
    }
}

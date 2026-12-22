#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayCallResolutionTests {
    @Test func indexedRightReductionSelectsBundledArrayOverloads() throws {
        let ctx = try semaContext(from: """
        fun generic(values: Array<Int>): Any =
            values.reduceRightIndexed(operation = { index: Int, value: Int, accumulator: Any ->
                if (index == 0) value else accumulator
            })
        fun primitive(values: DoubleArray): Double =
            values.reduceRightIndexed { index, value, accumulator -> index + value - accumulator }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let calls = memberCallExprIDs(named: "reduceRightIndexed", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == 2)
        let int = sema.types.intType
        let double = sema.types.doubleType
        let expected = [[int, int, sema.types.anyType], [int, double, double]]
        for (call, params) in zip(calls, expected) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [names.kotlin, names.collections, names.reduceRightIndexed])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            guard case let .memberCall(_, _, _, arguments, _) = ast.arena.expr(call),
                  let operation = arguments.first,
                  let operationType = sema.bindings.exprType(for: operation.expr),
                  case let .functionType(function) = sema.types.kind(of: operationType)
            else {
                Issue.record("Expected the selected reduction to bind its three-argument callback")
                continue
            }
            #expect(function.params == params)
        }
    }

    @Test func rightReductionBindsConcreteArrayCallbackParameters() throws {
        let ctx = try semaContext(from: """
        fun concrete(values: Array<Double>): Double =
            values.reduceRight { value, accumulator -> value - accumulator }

        fun widened(values: Array<Int>): Any =
            values.reduceRight { value: Int, accumulator: Any ->
                if (value == 2) accumulator else "wide"
            }

        fun nullable(values: Array<Double?>): Double? =
            values.reduceRight { value, accumulator ->
                if (value == null) accumulator else value - (accumulator ?: 0.0)
            }

        fun primitive(values: DoubleArray): Double =
            values.reduceRight { value, accumulator -> value - accumulator }

        fun indexed(values: DoubleArray): Double =
            values.foldIndexed(0.5) { index, accumulator, value -> value - accumulator + index }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let double = sema.types.doubleType
        let int = sema.types.intType
        let nullableDouble = sema.types.makeNullable(double)
        let expected: [[TypeID]] = [
            [double, double],
            [int, sema.types.anyType],
            [nullableDouble, nullableDouble],
            [double, double],
            [int, double, double],
        ]
        let names = KnownCompilerNames(interner: ctx.interner)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, InternedString, ExprID)? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .memberCall(_, name, _, args, _) = expr,
                  name == names.reduceRight || name == names.foldIndexed,
                  let last = args.last
            else { return nil }
            return (id, name, last.expr)
        }
        try #require(calls.count == expected.count)
        for ((call, name, lambda), params) in zip(calls, expected) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [names.kotlin, names.collections, name])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let lambdaType = try #require(sema.bindings.exprType(for: lambda))
            guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                Issue.record("Expected array reduction to bind a Kotlin callback")
                continue
            }
            #expect(function.params == params)
        }
    }

    @Test(arguments: [
        "class IntArray(val label: String)",
        "class LocalArray(val label: String)\ntypealias IntArray = LocalArray",
    ])
    func declarationsInCurrentScopeShadowBuiltinArrayName(declaration: String) throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun make(): IntArray = IntArray("local")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let call = try call(named: "IntArray", in: ctx)
        let callType = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(classType) = sema.types.kind(of: callType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected the scoped IntArray declaration to determine the expression type")
            return
        }
        #expect(classSymbol.fqName.first != ctx.interner.intern("kotlin"))
        #expect(sema.bindings.stdlibSpecialCallKind(for: call) == nil)
    }

    @Test
    func visibleFunctionBlocksTypeAliasArrayInterception() throws {
        let ctx = try semaContext(
            from: """
            typealias Values<T> = Array<T>
            fun Values(): Int = 1
            fun make(): Array<Int> = Values(1) { 0 }
            """,
            expecting: [.error()],
            includeStdlib: true
        )
        let call = try call(named: "Values", in: ctx)
        #expect(ctx.sema?.bindings.stdlibSpecialCallKind(for: call) == nil)
    }

    @Test
    func aliasExpansionSelectsGenericAndPrimitiveArrayTargets() throws {
        let ctx = try semaContext(from: """
        typealias GenericArray<T> = Array<T>
        typealias NestedArray<T> = GenericArray<T>
        typealias IntValues = IntArray
        fun generic() = NestedArray<Int>(1) { it }
        fun primitive() = IntValues(1) { it }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let genericArray = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("Array"),
        ]))
        let intArray = try #require(sema.symbols.lookup(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("IntArray"),
        ]))
        let genericCall = try call(named: "NestedArray", in: ctx)
        let primitiveCall = try call(named: "IntValues", in: ctx)

        guard let genericType = sema.bindings.exprType(for: genericCall),
              case let .classType(genericClass) = sema.types.kind(of: genericType),
              let primitiveType = sema.bindings.exprType(for: primitiveCall),
              case let .classType(primitiveClass) = sema.types.kind(of: primitiveType)
        else {
            Issue.record("Expected both type alias array expressions to have class types")
            return
        }
        #expect(genericClass.classSymbol == genericArray)
        #expect(genericClass.args == [.invariant(sema.types.intType)])
        #expect(primitiveClass.classSymbol == intArray)
        #expect(sema.bindings.stdlibSpecialCallKind(for: genericCall) == .arrayConstructor)
        #expect(sema.bindings.stdlibSpecialCallKind(for: primitiveCall) == .arrayConstructor)
    }

    private func call(named name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let expectedName = ctx.interner.intern(name)
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == expectedName,
                  let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                continue
            }
            return exprID
        }
        Issue.record("Expected a user call to \(name)")
        throw TestFailure.missingCall
    }

    @Test
    func copyOfWithMoreThan255ArgumentsIsRejectedAsInvalidArity() {
        let control = makeContext("""
        fun widen(values: IntArray) = values.copyOf(2)
        """)
        #expect(!control.diagnostics.hasError, "\(control.diagnostics.diagnostics)")

        let arguments = Array(repeating: "0", count: 256).joined(separator: ", ")
        let ctx = makeContext("""
        fun widen(values: IntArray) = values.copyOf(\(arguments))
        """)

        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    private func arrayCandidateContext(
        _ source: String,
        expecting: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try semaContext(
            from: [
                """
                package kotlin.collections
                import kotlin.CharArray
                fun CharArray.sumOf(selector: (Any) -> Int): Int = 0
                """,
                source,
            ],
            expecting: expecting,
            includeStdlib: false
        )
    }

    private func assertResolvedCandidate(
        _ source: String,
        expectedFQName: [String]
    ) throws {
        let ctx = try arrayCandidateContext(source)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName == expectedFQName.map(ctx.interner.intern))
    }

    @Test
    func suspendMismatchKeepsTheStandardLibraryCandidate() throws {
        _ = try arrayCandidateContext(
            """
            package test.suspend
            import kotlin.CharArray
            import kotlin.collections.sumOf
            suspend fun CharArray.sumOf(selector: (Any) -> Int): Int = 99
            fun use(array: CharArray) {
                array.sumOf { 1 }
            }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution."),
            ]
        )
    }

    @Test
    func broaderReceiverDoesNotSuppressTheMoreSpecificStandardLibraryCandidate() throws {
        try assertResolvedCandidate(
            """
            package test.receiver
            import kotlin.CharArray
            import kotlin.collections.sumOf
            fun Any.sumOf(selector: (Any) -> Int): Int = 99
            fun use(array: CharArray) {
                array.sumOf { 1 }
            }
            """,
            expectedFQName: ["kotlin", "collections", "sumOf"]
        )
    }

    @Test
    func namedArgumentAndVarargMismatchKeepTheStandardLibraryCandidate() throws {
        let ctx = try arrayCandidateContext("""
        package test.named
        import kotlin.CharArray
        import kotlin.collections.sumOf
        fun CharArray.sumOf(operation: (Any) -> Int): Int = 99
        fun CharArray.sumOf(vararg selector: (Any) -> Int): Int = 100
        fun use(array: CharArray) {
            array.sumOf(operation = { 1 })
            array.sumOf(selector = { 1 })
        }
        """)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        let sema = try #require(ctx.sema)
        let chosenNames = try calls.map { call -> [InternedString] in
            let binding = try #require(sema.bindings.callBinding(for: call))
            return try #require(sema.symbols.symbol(binding.chosenCallee)).fqName
        }
        #expect(chosenNames == [
            ["test", "named", "sumOf"].map(ctx.interner.intern),
            ["kotlin", "collections", "sumOf"].map(ctx.interner.intern),
        ])
    }
}

private enum TestFailure: Error {
    case missingCall
}
#endif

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
    func identicalScopedPrimitiveArraySumOfShadowsDefaultCandidate() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.sumOf(selector: (Int) -> Int): Int = 0
            fun LongArray.sumOf(selector: (Long) -> Long): Long = 0L
            """,
            """
            package test.shadow
            private fun IntArray.sumOf(selector: (Int) -> Int): Int = 9
            private fun LongArray.sumOf(operation: (Long) -> Long): Long = 9L
            fun local(a: IntArray): Int = a.sumOf(selector = { 3 })
            fun standard(a: LongArray): Long = a.sumOf(selector = { 3L })
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let sema = try #require(ctx.sema)
        let paths = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            return try #require(sema.symbols.symbol(binding.chosenCallee)).fqName
        }
        #expect(paths == [
            ["test", "shadow", "sumOf"].map(ctx.interner.intern),
            ["kotlin", "collections", "sumOf"].map(ctx.interner.intern),
        ])
    }

    @Test
    func userArrayAggregatesKeepTheirTierOverTheDefaultDeclarations() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.sumOf(selector: (Int) -> Int): Int = 0
            fun IntArray.count(predicate: (Int) -> Boolean): Int = 0
            """,
            """
            package test.shadow
            fun IntArray.sumOf(operation: (Int) -> Int): Int = 99
            fun IntArray.count(predicate: (Int) -> Boolean): Int = 99
            fun topLevel(a: IntArray): Int = a.sumOf { it } + a.count { true }
            fun local(a: IntArray, f: (Int) -> Int): Int {
                fun IntArray.sumOf(operation: (Int) -> Int): Int = 7
                return a.sumOf { it } + a.sumOf(f)
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        func chosenPaths(_ name: String) throws -> [[String]] {
            try memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
                .map { call in
                    let binding = try #require(sema.bindings.callBinding(for: call))
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    return symbol.fqName.map(ctx.interner.resolve)
                }
        }
        let sumOfPaths = try chosenPaths("sumOf")
        try #require(sumOfPaths.count == 3)
        #expect(sumOfPaths[0] == ["test", "shadow", "sumOf"])
        #expect(sumOfPaths[1] == sumOfPaths[2])
        #expect(sumOfPaths[1].first?.hasPrefix("__localfun") == true)
        #expect(try chosenPaths("count") == [["test", "shadow", "count"]])
    }

    @Test
    func nearerArrayExtensionShadowsMatchingDefaultOverloadWithoutNameSpecialCase() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 0
            """,
            """
            package test.shadow
            private fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 7
            fun local(a: IntArray): Int = a.indexOfFirst(predicate = { it > 1 })
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let id = try #require(memberCallExprIDs(named: "indexOfFirst", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(selected.fqName == ["test", "shadow", "indexOfFirst"].map(ctx.interner.intern))
    }

    @Test
    func explicitlyImportedArrayExtensionShadowsMatchingPackageOverload() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 0
            """,
            """
            package test.shadow
            import kotlin.collections.indexOfFirst
            private fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 7
            fun imported(a: IntArray): Int = a.indexOfFirst(predicate = { it > 1 })
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let id = try #require(memberCallExprIDs(named: "indexOfFirst", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: id))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(selected.fqName == ["kotlin", "collections", "indexOfFirst"].map(ctx.interner.intern))
    }

    @Test
    func equallyRankedImportedArrayExtensionsStayAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 0
            """,
            """
            package alternatives
            fun IntArray.indexOfFirst(predicate: (Int) -> Boolean): Int = 7
            """,
            """
            package test.shadow
            import alternatives.indexOfFirst
            import kotlin.collections.indexOfFirst
            fun sameTier(a: IntArray): Int = a.indexOfFirst(predicate = { it > 1 })
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

    @Test
    func exactTwoArgumentArrayExtensionUsesOrdinaryScope() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyOfRange(fromIndex: Int, toIndex: Int): IntArray = this
            """,
            """
            package test.shadow
            private fun IntArray.copyOfRange(fromIndex: Int, toIndex: Int): IntArray = this
            fun positional(a: IntArray) = a.copyOfRange(0, 2)
            fun named(a: IntArray) = a.copyOfRange(fromIndex = 0, toIndex = 2)
            fun reordered(a: IntArray) = a.copyOfRange(toIndex = 2, fromIndex = 0)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "copyOfRange", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let sema = try #require(ctx.sema)
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName == ["test", "shadow", "copyOfRange"].map(ctx.interner.intern))
        }
    }

    @Test
    func equallyRankedTwoArgumentArrayExtensionsStayAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyOfRange(fromIndex: Int, toIndex: Int): IntArray = this
            """,
            """
            package alternatives
            fun IntArray.copyOfRange(fromIndex: Int, toIndex: Int): IntArray = this
            """,
            """
            package test.shadow
            import alternatives.copyOfRange
            import kotlin.collections.copyOfRange
            fun sameTier(a: IntArray) = a.copyOfRange(fromIndex = 0, toIndex = 2)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

    @Test(arguments: [true, false])
    func defaultedArrayExtensionRespectsScopeAndApplicability(nearerHasDefault: Bool) throws {
        let defaultSuffix = nearerHasDefault ? " = 0" : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int, startIndex: Int = 0): IntArray =
                destination
            """,
            """
            package test.shadow
            private fun IntArray.copyInto(
                destination: IntArray, destinationOffset: Int, startIndex: Int\(defaultSuffix)
            ): IntArray = destination
            fun use(a: IntArray, b: IntArray) = a.copyInto(b, destinationOffset = 1)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "copyInto", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let owner = nearerHasDefault ? ["test", "shadow"] : ["kotlin", "collections"]
        #expect(selected.fqName == (owner + ["copyInto"]).map(ctx.interner.intern))
    }

    @Test
    func equallyRankedDefaultedArrayExtensionsStayAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int, startIndex: Int = 0): IntArray =
                destination
            """,
            """
            package alternatives
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int, startIndex: Int = 1): IntArray =
                destination
            """,
            """
            package test.shadow
            import alternatives.copyInto
            import kotlin.collections.copyInto
            fun sameTier(a: IntArray, b: IntArray) = a.copyInto(b, destinationOffset = 1)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

    @Test(arguments: [true, false])
    func viableNearerArrayExtensionPrecedesShorterLowerTier(argumentFitsNearer: Bool) throws {
        let parameter = argumentFitsNearer ? "Int" : "String"
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int): IntArray = destination
            """,
            """
            package test.shadow
            private fun IntArray.copyInto(
                destination: IntArray, destinationOffset: \(parameter), useDefaults: Boolean = true
            ): IntArray = destination
            fun use(a: IntArray, b: IntArray) = a.copyInto(b, destinationOffset = 1)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "copyInto", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let owner = argumentFitsNearer ? ["test", "shadow"] : ["kotlin", "collections"]
        #expect(selected.fqName == (owner + ["copyInto"]).map(ctx.interner.intern))
    }

    @Test(arguments: [true, false])
    func viableArrayTierPreservesSuspendContext(isSuspendCaller: Bool) throws {
        let modifier = isSuspendCaller ? "suspend " : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int): IntArray = destination
            """,
            """
            package test.shadow
            private suspend fun IntArray.copyInto(
                destination: IntArray, destinationOffset: Int, flag: Boolean = false
            ): IntArray = destination
            \(modifier)fun use(a: IntArray, b: IntArray): IntArray = a.copyInto(b, destinationOffset = 1)
            """,
        ], expecting: isSuspendCaller ? [] : [.error("KSWIFTK-SEMA-0308")], includeStdlib: false)
        if isSuspendCaller {
            let ast = try #require(ctx.ast)
            let call = try #require(memberCallExprIDs(named: "copyInto", in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let sema = try #require(ctx.sema)
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.isSuspend == true)
        }
    }

    @Test
    func viableArrayTierDoesNotUseReturnTypeToChooseOuterOverload() throws {
        _ = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.copyInto(destination: IntArray, destinationOffset: Int): IntArray = destination
            """,
            """
            package test.shadow
            private fun IntArray.copyInto(
                destination: IntArray, destinationOffset: Int, flag: Boolean = false
            ): String = "nearer"
            fun use(a: IntArray, b: IntArray): IntArray = a.copyInto(b, destinationOffset = 1)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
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
@Suite
struct ArrayDeclaredCandidateTests {
    @Test(arguments: [false, true])
    func primitiveLastUsesOrdinaryExtensionScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.last(): Int = 1
        fun IntArray.lastOrNull(predicate: (Int) -> Boolean): Int? = null
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray): Int = values.last()
            fun safe(values: IntArray?): Int? = values?.lastOrNull(predicate = { it > 0 })
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["last", "lastOrNull"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }

    @Test(arguments: [false, true])
    func primitiveFirstUsesOrdinaryExtensionScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.first(): Int = 1
        fun IntArray.firstOrNull(predicate: (Int) -> Boolean): Int? = null
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun direct(values: IntArray): Int = values.first()
            fun safe(values: IntArray?): Int? = values?.firstOrNull(predicate = { it > 0 })
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["first", "firstOrNull"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }

    @Test(arguments: [false, true])
    func primitiveSearchUsesOrdinaryExtensionScope(useLocal: Bool) throws {
        let local = useLocal ? """
        private fun IntArray.find(predicate: (Int) -> Boolean): Int? = null
        private fun IntArray.findLast(predicate: (Int) -> Boolean): Int? = null
        """ : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun IntArray.find(predicate: (Int) -> Boolean): Int? = null
            fun IntArray.findLast(predicate: (Int) -> Boolean): Int? = null
            """,
            """
            package witness
            \(local)
            fun forward(value: IntArray): Int? = value.find { it > 0 }
            fun backward(value: IntArray?): Int? = value?.findLast(predicate = { it > 0 })
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for searchName in ["find", "findLast"] {
            let name = ctx.interner.intern(searchName)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [searchName]).map(ctx.interner.intern)])
        }
    }

    @Test
    func resolvesSharedAndPrimitiveOnlyOperationsToExactArrayOverloads() throws {
        let context = try semaContext(from: """
            fun copyGeneric(values: Array<String>): Array<String?> = values.copyOf(3)
            fun copyPrimitive(values: IntArray): IntArray = values.copyOf(3)
            fun joinPrimitive(values: IntArray): String = values.joinToString(transform = { it.toString() })
            fun window(values: IntArray): IntArray = values.copyOfRange(0, 1)
            fun foldPrimitive(values: DoubleArray): Double = values.fold(0.5) { acc, next -> acc + next }
            """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let keys = ["copyOf", "joinToString", "copyOfRange", "fold"]
        var actual: [String: [String]] = [:]
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, range) = expr,
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let spelling = context.interner.resolve(name)
            guard keys.contains(spelling) else { continue }
            let call = ExprID(rawValue: Int32(index))
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let declaration = try #require(sema.symbols.symbol(callee))
            let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
            guard case let .classType(type) = sema.types.kind(of: sema.types.makeNonNullable(receiver)),
                  let nominal = sema.symbols.symbol(type.classSymbol) else {
                Issue.record("The chosen declaration lost its array receiver")
                continue
            }
            #expect(declaration.fqName.map(context.interner.resolve) == ["kotlin", "collections", spelling])
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            actual[spelling, default: []].append(context.interner.resolve(nominal.name))
        }
        #expect(actual["copyOf"]?.sorted() == ["Array", "IntArray"])
        #expect(actual["copyOfRange"] == ["IntArray"])
        #expect(actual["joinToString"] == ["IntArray"])
        #expect(actual["fold"] == ["DoubleArray"])
    }
}

extension ArrayDeclaredCandidateTests {
    @Test(arguments: [false, true])
    func primitiveQuantifiersUseOrdinaryExtensionScope(useLocal: Bool) throws {
        let declarations = """
        fun IntArray.any(): Boolean = true
        fun IntArray.all(predicate: (Int) -> Boolean): Boolean = true
        fun IntArray.none(predicate: (Int) -> Boolean): Boolean = false
        fun IntArray.count(predicate: (Int) -> Boolean): Int = 0
        """
        let local = useLocal ? declarations : ""
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            \(declarations)
            """,
            """
            package witness
            \(local)
            fun nonempty(values: IntArray?): Boolean? = values?.any()
            fun every(values: IntArray): Boolean = values.all { it > 0 }
            fun empty(values: IntArray): Boolean = values.none(predicate = { it < 0 })
            fun tally(values: IntArray): Int = values.count { it > 0 }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let prefix = useLocal ? ["witness"] : ["kotlin", "collections"]
        for member in ["any", "all", "none", "count"] {
            let name = ctx.interner.intern(member)
            let selected = sema.bindings.callBindings.values.compactMap {
                sema.symbols.symbol($0.chosenCallee)
            }.filter { $0.name == name }
            #expect(selected.map(\.fqName) == [(prefix + [member]).map(ctx.interner.intern)])
        }
    }
}
#endif

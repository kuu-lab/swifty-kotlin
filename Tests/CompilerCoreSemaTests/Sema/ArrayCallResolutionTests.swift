#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayCallResolutionTests {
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
#endif

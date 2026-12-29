@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import TestStdlibCache

struct NullableEndpointResolutionTests {
    @Test(arguments: [false, true])
    func userExtensionsWinOverDefaultImports(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
            class Payload(val accepted: Boolean)
            fun List<Payload>.firstOrNull(): String = "custom-first"
            fun <T> Collection<T>.lastOrNull(select: (Int) -> Boolean): String = "custom-last"
            fun chooseFirst(values: List<Payload>): String = values.firstOrNull()
            fun chooseLast(values: Collection<Payload>): String = values.lastOrNull { it > 0 }
            """, includeStdlib: includeStdlib)
    }

    @Test
    func bundledEndpointsPreserveNullabilityAndPredicateTypes() throws {
        let ctx = try semaContext(from: """
            class Payload(val accepted: Boolean)
            fun onIterable(items: Iterable<Payload>): Payload? = items.firstOrNull()
            fun onCollection(items: Collection<Payload>): Payload? = items.lastOrNull()
            fun firstList(items: List<Payload>): Payload? = items.firstOrNull { it.accepted }
            fun lastList(items: List<Payload>): Payload? = items.lastOrNull { it.accepted }
            fun firstCollection(items: Collection<Payload>): Payload? = items.firstOrNull { it.accepted }
            fun lastIterable(items: Iterable<Payload>): Payload? = items.lastOrNull { it.accepted }
            fun lastSafe(items: List<Payload>?): Payload? = items?.lastOrNull { it.accepted }
            fun firstSequence(items: Sequence<Int>): Int? = items.firstOrNull { it > 0 }
            fun lastRange(items: IntRange): Int? = items.lastOrNull()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let files = Set(ctx.options.inputs)
        var checkedCalls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let (name, range): (InternedString, SourceRange)
            switch expression {
            case let .memberCall(_, callee, _, _, site), let .safeMemberCall(_, callee, _, _, site):
                (name, range) = (callee, site)
            default:
                continue
            }
            guard files.contains(ctx.sourceManager.path(of: range.start.file)),
                  ["firstOrNull", "lastOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            checkedCalls += 1
        }
        #expect(checkedCalls == 9)
    }

    @Test
    func argumentsMustMatchAnExistingEndpointOverload() throws {
        _ = try semaContext(from: """
            fun incorrect(items: List<Int>) = items.firstOrNull(1, 2)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }
}

@Suite(.serialized)
struct IterableQueryBindingTests {
    @Test
    func sourceQueriesBindActualIterableAndListExtensions() throws {
        let ctx = try semaContext(from: """
        fun onIterable(values: Iterable<Int>): Boolean = values.none { it > 1 }
        fun onCollection(values: Collection<Int>): Boolean = values.none { it > 1 }
        fun onList(values: List<Int>): Boolean = values.none { it > 1 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let iterable = try #require(ctx.symbol("kotlin.collections.Iterable"))
        let list = try #require(ctx.symbol("kotlin.collections.List"))
        let owners = [iterable, iterable, list]
        let size = ctx.interner.intern("size")
        #expect(sema.bundledIndex.contains(owner: ["kotlin", "collections", "List"].map(ctx.interner.intern), name: size, arity: 0))
        #expect(!sema.bundledIndex.contains(owner: ["kotlin", "collections", "Iterable"].map(ctx.interner.intern), name: size, arity: 0))
        let calls = memberCallExprIDs(named: "none", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == owners.count)
        for (call, expectedOwner) in zip(calls, owners) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "none"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let receiver = try #require(sema.symbols.functionSignature(for: binding.chosenCallee)?.receiverType)
            guard case let .classType(type) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a nominal extension receiver")
                continue
            }
            #expect(type.classSymbol == expectedOwner)
            #expect(sema.bindings.exprType(for: call) == sema.types.booleanType)
        }
    }

    @Test
    func artifactQueriesKeepIterableAndListOverloadBindings() throws {
        let source = """
        fun countIterable(values: Iterable<Int>): Int {
            return values.count()
        }

        fun countIterablePredicate(values: Iterable<Int?>): Int {
            return values.count { it == null }
        }
        fun firstValue(values: Iterable<Int>): Int = values.first()

        fun firstMatching(values: Iterable<Int>): Int = values.first { it > 1 }

        fun firstNotNullValue(values: Iterable<Int>): String =
            values.firstNotNullOf { if (it > 1) "hit" else null }

        fun firstNotNullValueOrNull(values: Iterable<Int>): String? =
            values.firstNotNullOfOrNull { if (it > 1) "hit" else null }

        fun firstValueOrNull(values: Iterable<Int>): Int? = values.firstOrNull()

        fun firstMatchingOrNull(values: Iterable<Int>): Int? = values.firstOrNull { it > 1 }
        fun probe(values: Iterable<Int>, nullable: Iterable<String?>, list: List<Int>) {
            val iterableNone = values.none()
            val iterableNonePredicate = values.none { it > 1 }
            val nullableNone = nullable.none { it == null }
            val listNone = list.none()
            val listNonePredicate = list.none { it > 1 }
        }
        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let iterable = try #require(ctx.symbol("kotlin.collections.Iterable"))
        let list = try #require(ctx.symbol("kotlin.collections.List"))
        let size = ctx.interner.intern("size")
        #expect(sema.bundledIndex.contains(owner: ["kotlin", "collections", "List"].map(ctx.interner.intern), name: size, arity: 0))
        #expect(!sema.bundledIndex.contains(owner: ["kotlin", "collections", "Iterable"].map(ctx.interner.intern), name: size, arity: 0))
        let int = sema.types.intType
        let intOrNull = sema.types.makeNullable(int)
        let string = sema.types.stringType
        let stringOrNull = sema.types.makeNullable(string)
        let bool = sema.types.booleanType

        // Each row records the declared receiver, instantiated element and result,
        // and the optional lambda's public parameter label and inferred return.
        let rows: [(String, [(SymbolID, TypeID, TypeID, String?, TypeID?)])] = [
            ("count", [(iterable, int, int, nil, nil), (iterable, intOrNull, int, "predicate", bool)]),
            ("first", [(iterable, int, int, nil, nil), (iterable, int, int, "predicate", bool)]),
            ("firstOrNull", [(iterable, int, intOrNull, nil, nil), (iterable, int, intOrNull, "predicate", bool)]),
            ("firstNotNullOf", [(iterable, int, string, "transform", stringOrNull)]),
            ("firstNotNullOfOrNull", [(iterable, int, stringOrNull, "transform", stringOrNull)]),
            ("none", [(iterable, int, bool, nil, nil), (iterable, int, bool, "predicate", bool),
                      (iterable, stringOrNull, bool, "predicate", bool), (list, int, bool, nil, nil),
                      (list, int, bool, "predicate", bool)]),
        ]
        for (name, expectations) in rows {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == expectations.count, "Unexpected call count for \(name)")
            for (call, expected) in zip(calls, expectations) {
                let (owner, element, result, label, lambdaResult) = expected
                let binding = try #require(sema.bindings.callBinding(for: call))
                let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name])
                let receiver = try #require(signature.receiverType)
                guard case let .classType(type) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected a nominal receiver for \(name)")
                    continue
                }
                #expect(type.classSymbol == owner)
                #expect(sema.bindings.exprType(for: call) == result)
                #expect(signature.typeParameterSymbols.count == (label == "transform" ? 2 : 1))
                #expect(signature.parameterTypes.count == (label == nil ? 0 : 1))
                if name == "count" || name == "none" {
                    #expect(signature.returnType == result)
                } else {
                    guard case let .typeParam(declaredResult) = sema.types.kind(of: signature.returnType) else {
                        Issue.record("Expected a generic return for \(name)")
                        continue
                    }
                    #expect(declaredResult.symbol == (label == "transform" ?
                        signature.typeParameterSymbols.last : signature.typeParameterSymbols.first))
                    #expect(declaredResult.nullability == (name.hasSuffix("OrNull") ? .nullable : .nonNull))
                }
                if label == "transform" {
                    #expect(signature.typeParameterUpperBoundsList.last == [sema.types.anyType])
                } else {
                    #expect(binding.substitutedTypeArguments == [element])
                }
                if let label, let lambdaResult {
                    let parameter = try #require(signature.valueParameterSymbols.first)
                    #expect(sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) } == label)
                    guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
                          let argument = args.first,
                          let type = sema.bindings.exprType(for: argument.expr),
                          case let .functionType(lambda) = sema.types.kind(of: type)
                    else {
                        Issue.record("Expected a typed lambda for \(name)")
                        continue
                    }
                    #expect(lambda.params == [element])
                    #expect(lambda.returnType == lambdaResult)
                }
            }
        }
    }
}

@Suite
struct IterableSearchOverloadResolutionTests {
    @Test(arguments: ["indexOf", "lastIndexOf"], ["Iterable", "Collection"])
    func infersDeclaredCollectionSearchOverloads(name: String, receiver: String) throws {
        let stdlibSurface = """
        package kotlin.collections
        fun <T> \(receiver)<T>.\(name)(element: T): Int = 0
        """
        let source = """
        package test
        private fun \(receiver)<Int>.\(name)(element: String): String = element

        fun custom(values: \(receiver)<Int>): String = values.\(name)("custom")
        fun standard(values: \(receiver)<Int>): Int = values.\(name)(42)
        """
        let ctx = try semaContext(
            from: [stdlibSurface, source], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: name, in: ast, path: ctx.options.inputs[1], ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        let chosenPaths = try calls.map { expr -> String in
            let call = try #require(sema.bindings.callBindings[expr])
            let file = try #require(sema.symbols.sourceFileID(for: call.chosenCallee))
            return ctx.sourceManager.path(of: file)
        }
        #expect(chosenPaths == [ctx.options.inputs[1], ctx.options.inputs[0]])
    }
}

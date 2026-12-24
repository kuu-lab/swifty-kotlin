@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite(.serialized)
struct IterableQueryBindingTests {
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

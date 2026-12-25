@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

struct GroupBySourceResolutionTests {
    @Test
    func bindsBothSelectorsFromNestedReceiverTypes() throws {
        let ctx = try semaContext(from: """
        fun keyOnly(items: List<List<String?>>): Map<String?, List<List<String?>>> =
            items.groupBy { it[0] }

        fun byValues(items: Iterable<String?>): Map<String?, List<Int?>> =
            items.groupBy(valueTransform = { it?.length }, keySelector = { it })

        fun sequenceValues(items: Sequence<String?>): Map<Int?, List<String?>> =
            items.groupBy({ it?.length }) { it }

        fun rangeValues(items: IntRange): Map<Boolean, List<Int>> =
            items.groupBy { it > 0 }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let ids = memberCallExprIDs(
            named: "groupBy",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 4)
        for id in ids {
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(id) else {
                Issue.record("Expected a member call")
                continue
            }
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            #expect(args.allSatisfy { !sema.bindings.isCollectionHOFLambdaExpr($0.expr) })
        }
    }

    @Test
    func diagnosesMissingRequiredSelector() throws {
        let ctx = try semaContext(from: """
        fun invalid(items: List<Int>) = items.groupBy()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }
}

struct PartitionSourceResolutionTests {
    @Test(arguments: [false, true])
    func infersNestedAndNullableReceiverTypesWithoutRuntimeLambdaABI(fromArtifact: Bool) throws {
        if fromArtifact {
            TestStdlibCache.shared.prepare()
        }
        let ctx = try semaContext(from: """
        fun fromList(items: List<List<String?>>): Pair<List<List<String?>>, List<List<String?>>> =
            items.partition { it[0]?.length == 1 }

        fun fromIterable(items: Iterable<String?>, min: Int, max: Int): Pair<List<String?>, List<String?>> =
            items.partition(predicate = { (it?.length ?: 0) in min..max })

        fun fromSequence(items: Sequence<String?>): Pair<List<String?>, List<String?>> =
            items.partition { it?.length == 1 }

        fun fromRange(items: IntRange): Pair<List<Int>, List<Int>> =
            items.partition { it > 0 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: fromArtifact)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let ids = memberCallExprIDs(
            named: "partition",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 4)
        let expectedReceivers = ["List", "Iterable", "Sequence", "Iterable"]
        for (index, id) in ids.enumerated() {
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(id) else {
                Issue.record("Expected a member call")
                continue
            }
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let arg = try #require(args.first)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            let symbol = try #require(sema.symbols.symbol(target))
            let owner = symbol.fqName.dropLast().map(ctx.interner.resolve).joined(separator: ".")
            #expect(owner == "kotlin.collections")
            let receiverType = try #require(sema.symbols.functionSignature(for: target)?.receiverType)
            guard case let .classType(receiver) = sema.types.kind(of: receiverType) else {
                Issue.record("Expected a declared nominal receiver")
                continue
            }
            let receiverSymbol = try #require(sema.symbols.symbol(receiver.classSymbol))
            #expect(ctx.interner.resolve(receiverSymbol.name) == expectedReceivers[index])
            let externalLinkName = sema.symbols.externalLinkName(for: target)
            if fromArtifact {
                // The artifact names the exported Kotlin declaration; it must
                // not bind to a legacy runtime partition bridge.
                #expect(externalLinkName?.hasPrefix("kk_fn_partition_") == true)
            } else {
                #expect(externalLinkName == nil)
            }
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arg.expr))
        }
    }

    @Test
    func rejectsPredicateWithNonBooleanReturn() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun invalid(items: List<Int>) = items.partition { it + 1 }
        """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }
}

@Suite
struct DistinctDeclarationResolutionTests {
    @Test
    func declarationsPreserveElementTypesAcrossReceiverFamilies() throws {
        let context = try kirContext(from: """
        fun list(value: List<Int>): List<Int> = value.distinct()
        fun iterable(value: Iterable<String>): List<String> = value.distinct()
        fun set(value: Set<String>): List<String> = value.distinct()
        fun sequence(value: Sequence<Int>?): Sequence<Int>? = value?.distinct()
        fun array(value: Array<out String>): List<String> = value.distinct()
        fun primitive(value: IntArray): List<Int> = value.distinct()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let ids = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == context.interner.intern("distinct")
            default:
                return false
            }
        }
        #expect(ids.count == 6)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
        }
    }

    @Test
    func noStdlibDoesNotFabricateAListDistinctDeclaration() throws {
        _ = try semaContext(from: """
        fun missing(value: List<Int>) = value.distinct()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "distinct")])
    }

    @Test
    func invalidDistinctShapesAndNonIterableReceiverAreRejected() throws {
        _ = try semaContext(from: """
        fun a(value: List<Int>) = value.distinct(42)
        fun b(value: Sequence<Int>) = value.distinct(callback = { x: Int -> x })
        fun c(value: Map<Int, Int>) = value.distinct()
        """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}

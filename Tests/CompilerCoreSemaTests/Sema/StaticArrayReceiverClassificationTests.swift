@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StaticArrayReceiverClassificationTests {
    @Test
    func arrayVarargsKeepCollectionMarkerWithoutBecomingSequences() throws {
        let ctx = makeContextFromSource("""
        fun probe(vararg varargValues: String): String = varargValues.toString()
        fun <T> generic(vararg genericValues: T): String = genericValues.toString()
        fun projection(projectedValues: Array<out String>): String = projectedValues.toString()
        fun sequence(sequenceValues: Sequence<String>): String = sequenceValues.toString()
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)
        for (name, isVararg, isSequence) in [
            ("varargValues", true, false),
            ("genericValues", true, false),
            ("projectedValues", false, false),
            ("sequenceValues", false, true),
        ] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                guard case let .memberCall(receiver, member, _, _, _) = expr,
                      member == ctx.interner.intern("toString"),
                      case let .nameRef(referenced, _) = ast.arena.expr(receiver)
                else { return false }
                return referenced == ctx.interner.intern(name)
            })
            guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call) else {
                Issue.record("Missing receiver for \(name)")
                continue
            }
            let classification = classifier.classify(receiverID: receiver, ast: ast)
            #expect(classification.isArrayReceiver == !isSequence, "\(name)")
            #expect(classification.isSequenceReceiver == isSequence, "\(name)")
            #expect(!classification.isSyntheticSequenceReceiver, "\(name)")
            if !isSequence {
                #expect(!classification.isCollectionReceiver, "\(name)")
            }
            if isVararg {
                #expect(sema.bindings.isCollectionExpr(receiver), "\(name)")
            }
        }
    }

    @Test
    func varargTransformsUseArrayDeclarationsAndKeepSequenceTransformsSeparate() throws {
        let ctx = makeContextFromSource("""
        fun arrayMap(vararg arrayValues: String): List<Int> = arrayValues.mapNotNull { it.toIntOrNull() }
        fun arrayFlat(vararg arrayValues: String): List<String> = arrayValues.flatMap { listOf(it) }
        fun projectedMap(projectedValues: Array<out String>): List<Int> = projectedValues.mapNotNull { it.toIntOrNull() }
        fun projectedFlat(projectedValues: Array<out String>): List<String> = projectedValues.flatMap { listOf(it) }
        fun sequenceMap(sequenceValues: Sequence<String>): Sequence<Int> = sequenceValues.mapNotNull { it.toIntOrNull() }
        fun sequenceFlat(sequenceValues: Sequence<String>): Sequence<String> = sequenceValues.flatMap { listOf(it) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)

        for (name, receiver, namespace) in [
            ("arrayValues", ["kotlin", "Array"], "collections"),
            ("projectedValues", ["kotlin", "Array"], "collections"),
            ("sequenceValues", ["kotlin", "sequences", "Sequence"], "sequences"),
        ] {
            for method in ["mapNotNull", "flatMap"] {
                let call = try #require(firstExprID(in: ast) { _, expr in
                    guard case let .memberCall(input, member, _, _, _) = expr,
                          member == ctx.interner.intern(method),
                          case let .nameRef(referenced, _) = ast.arena.expr(input)
                    else { return false }
                    return referenced == ctx.interner.intern(name)
                })
                let binding = try #require(sema.bindings.callBinding(for: call))
                let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiverType, sema: sema))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(callee.fqName.map(ctx.interner.resolve) == ["kotlin", namespace, method])
                #expect(receiverSymbol.fqName.map(ctx.interner.resolve) == receiver)
                if namespace == "collections" {
                    guard case let .classType(array) = sema.types.kind(of: receiverType),
                          case .out = array.args.first
                    else {
                        Issue.record("Expected the read-only Array receiver for \(method)")
                        continue
                    }
                }
            }
        }
    }
}

@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct DestinationHOFBoundLeanMigrationTests {
    private static let collectionSurface = """
    package kotlin.collections

    class ArrayList<E> : MutableCollection<E> { constructor() }

    interface Map<K, out V>
    interface MutableMap<K, V> : Map<K, V>
    class HashMap<K, V> : MutableMap<K, V> { constructor() }
    """

    private static let pairSurface = """
    package kotlin

    class Pair<out A, out B>(val first: A, val second: B)
    """

    private func semaContextOnMinimalSurface(
        _ source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> (ctx: CompilationContext, path: String) {
        let ctx = try semaContext(
            from: [Self.collectionSurface, Self.pairSurface, source],
            expecting: expected,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        return (ctx, ctx.options.inputs[2])
    }

    @Test
    func typedBridgePlansProjectionsAndNothingFallbacks() {
        let validMap = LeanDestinationHOFBoundPlanner.plan(
            callee: .associateTo,
            isMapReceiver: false,
            argumentCount: 2,
            projection0: .invariant,
            projection1: .out
        )
        #expect(validMap.bound == .mutableMap)
        #expect(validMap.arity == 2)
        #expect(validMap.argument(at: 0) == .useProjection)
        #expect(validMap.argument(at: 1) == .useProjection)

        let shortMap = LeanDestinationHOFBoundPlanner.plan(
            callee: .associateTo,
            isMapReceiver: false,
            argumentCount: 1,
            projection0: .invariant,
            projection1: .missing
        )
        #expect(shortMap.argument(at: 0) == .nothing)
        #expect(shortMap.argument(at: 1) == .nothing)

        let starCollection = LeanDestinationHOFBoundPlanner.plan(
            callee: .mapTo,
            isMapReceiver: false,
            argumentCount: 1,
            projection0: .star,
            projection1: .missing
        )
        #expect(starCollection.bound == .mutableCollection)
        #expect(starCollection.arity == 1)
        #expect(starCollection.argument(at: 0) == .nothing)
        #expect(starCollection.argument(at: 1) == .unused)

        let mapFilter = LeanDestinationHOFBoundPlanner.plan(
            callee: .filterTo,
            isMapReceiver: true,
            argumentCount: 2,
            projection0: .invariant,
            projection1: .invariant
        )
        #expect(mapFilter.bound == .mutableMap)
        #expect(mapFilter.arity == 2)

        let collectionFilter = LeanDestinationHOFBoundPlanner.plan(
            callee: .filterTo,
            isMapReceiver: false,
            argumentCount: 1,
            projection0: .invariant,
            projection1: .missing
        )
        #expect(collectionFilter.bound == .mutableCollection)
        #expect(collectionFilter.arity == 1)
    }

    @Test
    func mapToBindsMutableCollectionDestinationOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.ArrayList
        import kotlin.collections.List

        fun probe(values: List<String>) {
            values.mapTo(ArrayList<String>()) { it }
        }
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "mapTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        guard case let .classType(classType) = sema.types.kind(of: resultType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected mapTo to return the ArrayList destination type, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(ctx.interner.resolve(classSymbol.name) == "ArrayList")
        #expect(
            classType.args == [.invariant(sema.types.stringType)],
            "Expected mapTo to preserve ArrayList<String>, got \(sema.types.renderType(resultType))"
        )
    }

    @Test
    func mapToRejectsContravariantViolationOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.ArrayList
            import kotlin.collections.List

            fun probe(values: List<String>, transform: (String) -> String) {
                values.mapTo(ArrayList<Int>(), transform)
            }
            """,
            expecting: [.error("KSWIFTK-TYPE-0001", containing: "MutableCollection<in String>")]
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-TYPE-0001", severity: .error)
        #expect(boundErrors.count == 1)
        #expect(boundErrors[0].message.contains("ArrayList<Int>"))
    }

    @Test
    func associateToBindsMutableMapDestinationOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.HashMap
        import kotlin.collections.List
        import kotlin.Pair

        fun probe(values: List<String>) {
            values.associateTo(HashMap<String, String>()) { Pair<String, String>(it, it) }
        }
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "associateTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        guard case let .classType(classType) = sema.types.kind(of: resultType),
              let classSymbol = sema.symbols.symbol(classType.classSymbol)
        else {
            Issue.record("Expected associateTo to return the HashMap destination type, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(ctx.interner.resolve(classSymbol.name) == "HashMap")
        #expect(
            classType.args == [.invariant(sema.types.stringType), .invariant(sema.types.stringType)],
            "Expected associateTo to preserve HashMap<String, String>, got \(sema.types.renderType(resultType))"
        )
    }

    @Test
    func associateToRejectsMutableMapValueViolationOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.HashMap
            import kotlin.collections.List
            import kotlin.Pair

            fun probe(values: List<String>, transform: (String) -> Pair<String, String>) {
                values.associateTo(HashMap<String, Int>(), transform)
            }
            """,
            expecting: [.error("KSWIFTK-TYPE-0001", containing: "MutableMap<in String, in String>")]
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-TYPE-0001", severity: .error)
        #expect(boundErrors.count == 1)
    }

    @Test
    func starProjectedArrayListPassesNothingSeededInitialMapToBoundOnMinimalSurface() throws {
        let (ctx, path) = try semaContextOnMinimalSurface("""
        package test

        import kotlin.collections.ArrayList
        import kotlin.collections.List

        fun probe(values: List<String>, destination: ArrayList<*>, transform: (String) -> String) {
            values.mapTo(destination, transform)
        }
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "mapTo",
            in: ast,
            path: path,
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        #expect(resultType != sema.types.errorType)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0473", severity: .error).isEmpty)
    }

    @Test
    func nonClassDestinationUsesNothingSeededCollectionBoundOnMinimalSurface() throws {
        let (ctx, _) = try semaContextOnMinimalSurface(
            """
            package test

            import kotlin.collections.List

            fun probe(values: List<String>) {
                values.mapTo(1) { it }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0473", containing: "MutableCollection<in Nothing>")]
        )

        let boundErrors = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0473", severity: .error)
        #expect(boundErrors.count == 1)
    }
}

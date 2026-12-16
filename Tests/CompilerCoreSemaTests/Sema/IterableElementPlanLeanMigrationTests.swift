#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct IterableElementPlanLeanMigrationTests {
    private static let collectionDeclarations = """
    package kotlin.collections

    interface Iterable<out T>
    interface Collection<out E> : Iterable<E>
    interface List<out E> : Collection<E>
    interface Map<K, V>

    fun <T> List<T>.elementAt(index: Int): T = null!!
    fun <T> Iterable<T>.elementAt(index: Int): T = null!!
    fun <T> List<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T = defaultValue(index)
    fun <T> Iterable<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T = defaultValue(index)
    fun <T> List<T>.elementAtOrNull(index: Int): T? = null
    fun <T> Iterable<T>.elementAtOrNull(index: Int): T? = null
    """

    private static func makeMinimalFixtureContext(userSources: [String]) throws -> CompilationContext {
        let fixtureID = UUID().uuidString
        let collectionPath = "__bundled_iterable_element/Collections-\(fixtureID).kt"
        let userPaths = userSources.enumerated().map { index, _ in
            "/virtual/iterable-element-\(fixtureID)/User\(index).kt"
        }
        // Keep the fixture small, but mark the kotlin.collections declarations
        // as bundled source so they replace the compiler's synthetic collection
        // shells instead of colliding with them. The elementAt overloads remain
        // real source-backed declarations, which is what the Sema binding path
        // selects in the full bundled stdlib.
        let ctx = makeCompilationContext(
            inputs: [collectionPath] + userPaths,
            includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(
            path: collectionPath,
            contents: Data(collectionDeclarations.utf8),
            origin: .bundledStdlib
        )
        for (path, source) in zip(userPaths, userSources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return ctx
    }

    @Test
    func leanPlanCoversNamesReceiversArityShapesNullabilityAndSourcePolicy() throws {
        func plan(
            _ callee: String,
            sequence: Bool = false,
            collection: Bool = true,
            iterable: Bool = false,
            arguments: Int,
            safeCall: Bool = false
        ) throws -> LeanIterableElementPlan {
            try #require(LeanParser.iterableElementPlan(
                calleeName: callee,
                isSequenceReceiver: sequence,
                isCollectionReceiver: collection,
                isIterableReceiver: iterable,
                argumentCount: arguments,
                safeCall: safeCall
            ))
        }

        for name in ["elementAt", "elementAtOrNull"] {
            for safeCall in [false, true] {
                let migrated = try plan(name, arguments: 1, safeCall: safeCall)
                #expect(!migrated.applies, "\(name) must reach ordinary overload resolution")
                #expect(!migrated.arityAccepted)
                #expect(!migrated.wrapResultForSafeCall)
                #expect(migrated.sourceBindPolicy == .none)
                #expect(!migrated.unmarkHOFArgumentsAfterBind)
            }
        }

        let orElse = try plan("elementAtOrElse", arguments: 2)
        #expect(orElse.applies)
        #expect(orElse.arityAccepted)
        #expect(orElse.expectedArgumentCount == 2)
        #expect(orElse.defaultLambdaShape == .intToElement)
        #expect(!orElse.nullableElementResult)
        #expect(!orElse.wrapResultForSafeCall)
        #expect(orElse.sourceBindPolicy == .listThenIterable)
        #expect(orElse.unmarkHOFArgumentsAfterBind)

        #expect(try plan("elementAtOrElse", arguments: 2, safeCall: true).wrapResultForSafeCall)
        #expect(!(try plan("elementAtOrElse", arguments: 1).arityAccepted))
        #expect(!(try plan("elementAtOrElse", arguments: 3).arityAccepted))
        #expect(!(try plan("elementAtOrElse", sequence: true, arguments: 2).applies))
        #expect(!(try plan("elementAtOrElse", collection: false, iterable: false, arguments: 2).applies))
        #expect(try plan("elementAtOrElse", collection: false, iterable: true, arguments: 2).applies)
        #expect(!(try plan("elementAtOr", arguments: 1).applies))
        #expect(!(try plan("first", arguments: 1).applies))
        #expect(try plan("first", arguments: 1).sourceBindPolicy == .none)
    }

    @Test
    func semaBindsPositiveFixtureWithSourceOverloadsLambdaShapeAndNullability() throws {
        let source = """
        fun probe(values: List<Int>, iterable: Iterable<Int>, nullable: List<Int>?) {
            val listElement: Int = values.elementAt(0)
            val iterableElement: Int = iterable.elementAt(0)
            val listOrElse: Int = values.elementAtOrElse(8) { it + 100 }
            val iterableOrElse: Int = iterable.elementAtOrElse(8) { it + 100 }
            val listOrNull: Int? = values.elementAtOrNull(99)
            val iterableOrNull: Int? = iterable.elementAtOrNull(-1)
            val safeElement: Int? = nullable?.elementAt(0)
        }
        """
        let ctx = try Self.makeMinimalFixtureContext(userSources: [source])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputPaths = Set(ctx.options.inputs.filter { $0.contains("/User") })
        var bindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  inputPaths.contains(ctx.sourceManager.path(of: range.start.file))
            else { continue }

            let calleeName: InternedString
            let receiver: ExprID
            let arguments: [CallArgument]
            let isSafeCall: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(memberReceiver, callee, _, memberArguments, _):
                receiver = memberReceiver
                calleeName = callee
                arguments = memberArguments
                isSafeCall = false
            case let .safeMemberCall(memberReceiver, callee, _, memberArguments, _):
                receiver = memberReceiver
                calleeName = callee
                arguments = memberArguments
                isSafeCall = true
            default:
                continue
            }
            let name = ctx.interner.resolve(calleeName)
            guard ["elementAt", "elementAtOrElse", "elementAtOrNull"].contains(name) else { continue }
            bindings += 1

            let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let sourceReceiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(sourceReceiver)),
                  let owner = sema.symbols.symbol(receiverClass.classSymbol)
            else {
                Issue.record("Expected a nominal source extension receiver")
                continue
            }
            guard case let .nameRef(receiverName, _) = ast.arena.expr(receiver) else {
                Issue.record("Expected a named receiver in the fixture")
                continue
            }
            let expectedOwner = ctx.interner.resolve(receiverName) == "iterable"
                ? "kotlin.collections.Iterable"
                : "kotlin.collections.List"
            #expect(owner.fqName.map(ctx.interner.resolve).joined(separator: ".") == expectedOwner)

            let resultType = try #require(sema.bindings.exprType(for: id))
            let expectedNullability: Nullability = name == "elementAtOrNull" || isSafeCall ? .nullable : .nonNull
            #expect(sema.types.nullability(of: resultType) == expectedNullability)

            if name == "elementAtOrElse" {
                let lambdaArgument = try #require(arguments.last)
                let lambdaType = try #require(sema.bindings.exprType(for: lambdaArgument.expr))
                guard case let .functionType(lambdaFunction) = sema.types.kind(of: lambdaType) else {
                    Issue.record("Expected the elementAtOrElse default argument to be typed as a function")
                    continue
                }
                #expect(lambdaFunction.params == [sema.types.intType])
                #expect(lambdaFunction.returnType == sema.types.intType)
                #expect(!sema.bindings.isCollectionHOFLambdaExpr(lambdaArgument.expr))
            }
        }
        #expect(bindings == 7)
    }

    @Test
    func ordinaryElementAccessRejectsNonIntIndex() throws {
        let ctx = try Self.makeMinimalFixtureContext(userSources: [
            """
            fun invalidList(values: List<Int>) = values.elementAt("index")
            fun invalidIterable(values: Iterable<Int>) = values.elementAtOrNull("index")
            """,
        ])
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 2, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func semaRejectsNegativeArityAndReceiverFixtures() throws {
        let bodies = [
            "values.elementAt()",
            "values.elementAtOrElse(1)",
            "values.elementAtOrNull(0, 1)",
        ]
        let sources = bodies.enumerated().map { index, body in
            """
            package arity\(index)
            fun probe(values: List<Int>) { \(body) }
            """
        } + [
            """
            package receiver3
            fun probe(values: Map<String, Int>) { values.elementAt(0) }
            """,
        ]
        let ctx = try Self.makeMinimalFixtureContext(userSources: sources)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 4, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        for (index, input) in ctx.options.inputs.filter({ $0.contains("/User") }).enumerated() {
            let fileID = try #require(ctx.sourceManager.fileID(forPath: input))
            let errors = ctx.errorDiagnostics.filter { $0.primaryRange?.start.file == fileID }
            #expect(errors.count == 1, "Expected one diagnostic for fixture \(index), got \(errors)")
            let error = try #require(errors.first)
            #expect(["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0003", "KSWIFTK-TYPE-0001",
                     "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0002"].contains(error.code),
                    "Unexpected diagnostic for fixture \(index): \(errors)")
        }
    }

}
#endif

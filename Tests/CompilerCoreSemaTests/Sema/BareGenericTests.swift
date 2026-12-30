@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct BareGenericCastTests {
    @Test
    func inheritedMemberExtensionPreservesSourceArguments() throws {
        let ctx = try semaContext(from: """
        open class Desc<T : Any, R>(val t: T, val defaultValue: R?)
        class ArgD<T : Any, R>(t: T, dv: R?) : Desc<T, R>(t, dv)
        internal inline fun <reified T : Any> Any?.cast(): T = this as T
        fun <T : Any> f(d: Desc<T, List<T>>): Int =
            with((d.cast<Desc<T, List<T>>>()) as ArgD) {
                defaultValue?.toList()
                1
            }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func bareCastBindingsPreserveArgumentsAndNullability() throws {
        let ctx = try semaContext(from: """
        open class Base<A, B>
        open class Middle<X, Y> : Base<Y, X>()
        class Child<P, Q> : Middle<P, Q>()
        fun direct(x: Child<String, Int>) = x as Child
        fun inherited(x: Base<Int, String>) = x as Child
        fun safe(x: Base<Int, String>?) = x as? Child
        fun nullable(x: Base<Int, String>?) = x as Child?
        fun explicit(x: Base<Int, String>) = x as Child<Int, String>
        fun projected(x: Base<Int, String>) = x as Child<*, *>
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var casts: [ExprID] = []
        _ = firstExprID(in: ast) { id, expr in
            if isUserSourceExpr(id, in: ctx), case .asCast = expr { casts.append(id) }
            return false
        }
        struct ExpectedCast {
            let args: (TypeSystem) -> [TypeArg]
            let targetNullability: Nullability
            let resultNullability: Nullability
        }

        let expectedCasts: [ExpectedCast] = [
            ExpectedCast(
                args: { [.invariant($0.stringType), .invariant($0.intType)] },
                targetNullability: .nonNull,
                resultNullability: .nonNull
            ),
            ExpectedCast(
                args: { [.invariant($0.stringType), .invariant($0.intType)] },
                targetNullability: .nonNull,
                resultNullability: .nonNull
            ),
            ExpectedCast(
                args: { [.invariant($0.stringType), .invariant($0.intType)] },
                targetNullability: .nonNull,
                resultNullability: .nullable
            ),
            ExpectedCast(
                args: { [.invariant($0.stringType), .invariant($0.intType)] },
                targetNullability: .nullable,
                resultNullability: .nullable
            ),
            ExpectedCast(
                args: { [.invariant($0.intType), .invariant($0.stringType)] },
                targetNullability: .nonNull,
                resultNullability: .nonNull
            ),
            ExpectedCast(
                args: { _ in [.star, .star] },
                targetNullability: .nonNull,
                resultNullability: .nonNull
            ),
        ]

        #expect(casts.count == expectedCasts.count)
        for (cast, expected) in zip(casts, expectedCasts) {
            let target = try #require(sema.bindings.castTargetType(for: cast))
            guard case let .classType(targetClass) = sema.types.kind(of: target) else {
                Issue.record("Expected a nominal cast target")
                continue
            }
            #expect(targetClass.args == expected.args(sema.types))
            #expect(targetClass.nullability == expected.targetNullability)
            let result = try #require(sema.bindings.exprType(for: cast))
            #expect(sema.types.nullability(of: result) == expected.resultNullability)
        }
    }

    @Test
    func unrelatedSourceDoesNotInventArguments() throws {
        let ctx = try semaContext(from: """
        class Box<T>(val value: T)
        fun probe(x: Any) = x as Box
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let cast = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx), case .asCast = expr else { return false }
            return true
        })
        let target = try #require(sema.bindings.castTargetType(for: cast))
        guard case let .classType(targetClass) = sema.types.kind(of: target) else {
            Issue.record("Expected a nominal cast target")
            return
        }
        #expect(targetClass.args.isEmpty)
    }

    @Test
    func castInsideConsumedExpressionNarrowsLocalForLaterStatements() throws {
        // `(next as Node).removed()` evaluates `next as Node`
        // unconditionally, so `next` is `Node` for following statements even
        // though the cast is nested inside the initializer expression
        // (LockFreeLinkedList.remove's `finishRemove(next)` pattern).
        let ctx = try semaContext(from: """
        open class Node {
            fun removed(): Node = this
        }
        fun finishRemove(node: Node) {}
        fun test(x: Any) {
            val next = x
            val removed = (next as Node).removed()
            finishRemove(next)
            finishRemove(removed)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func castOnConditionallyEvaluatedPathDoesNotNarrowLocal() throws {
        // The elvis RHS and a `?.` call's arguments only run conditionally;
        // a cast there must not narrow the variable for following code.
        let ctx = try semaContext(from: """
        class Node
        fun finishRemove(node: Node) {}
        fun test(x: Node?, y: Any, z: Node?) {
            x ?: (y as Node)
            z?.let { (y as Node) }
            finishRemove(y)
        }
        """, expecting: [.error(count: 1)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct BareGenericTypeAliasTypeCheckTests {
    private func contextWithoutStdlib(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    @Test
    func publicBareTypeAliasFixtureIsAccepted() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        typealias L<T> = List<T>

        fun box(): String {
            val test: Collection<Int> = listOf(1, 2, 3)
            if (test !is L) return "test !is L"
            val test2 = test as L
            if (test.toList() != test2) return "test.toList() != test2"
            return "OK"
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0062" })
    }

    @Test
    func bareTypeAliasTypeChecksUseStarProjection() throws {
        let ctx = try contextWithoutStdlib("""
        class Box<T>
        typealias BoxAlias<T> = Box<T>
        fun check(value: Any) = value is BoxAlias
        fun cast(value: Any) = value as BoxAlias
        fun direct(value: Any) = value is Box
        """)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let check = try #require(firstExprID(in: ast) { id, expr in
            isUserSourceExpr(id, in: ctx) && {
                if case .isCheck = expr { return true }
                return false
            }()
        })
        let checkTarget = try #require(sema.bindings.isCheckTargetType(for: check))
        guard case let .classType(checkClass) = sema.types.kind(of: checkTarget) else {
            Issue.record("Expected the alias to expand to a class type")
            return
        }
        #expect(checkClass.args == [.star])

        let cast = try #require(firstExprID(in: ast) { id, expr in
            isUserSourceExpr(id, in: ctx) && {
                if case .asCast = expr { return true }
                return false
            }()
        })
        let castTarget = try #require(sema.bindings.castTargetType(for: cast))
        guard case let .classType(castClass) = sema.types.kind(of: castTarget) else {
            Issue.record("Expected the alias cast to expand to a class type")
            return
        }
        #expect(castClass.args == [.star])

        let userChecks = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  let expr = ast.arena.expr(id),
                  case .isCheck = expr
            else {
                return nil
            }
            return id
        }
        let directCheck = try #require(userChecks.last)
        let directTarget = try #require(sema.bindings.isCheckTargetType(for: directCheck))
        guard case let .classType(directClass) = sema.types.kind(of: directTarget) else {
            Issue.record("Expected the bare generic class to remain nominal")
            return
        }
        #expect(directClass.args.isEmpty)
    }

    @Test
    func explicitWrongAliasTypeArgumentCountStillDiagnoses() throws {
        let ctx = try contextWithoutStdlib("""
        class Box<T>
        typealias BoxAlias<T> = Box<T>
        fun invalid(value: Any) = value is BoxAlias<Int, String>
        """)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0062"
        })
    }

    @Test
    func parameterizedGenericChecksRejectErasedTypesAndAliases() throws {
        let ctx = try contextWithoutStdlib("""
        class List<T>
        typealias IntList = List<Int>
        fun invalid(value: Any) = value is List<Int>
        fun invalidAlias(value: Any) = value is IntList
        fun raw(value: Any) = value is List<*>
        fun alreadyKnown(value: List<Int>) = value is List<Int>
        """)

        let erasedTypeErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-ERASED-TYPE"
        }
        #expect(erasedTypeErrors.count == 2, "got: \(ctx.diagnostics.diagnostics)")
        #expect(erasedTypeErrors.allSatisfy { $0.message.contains("List<Int>") })
    }
}

@Suite
struct BareCollectionFactoryInferenceTests {
    @Test func bareFactoriesAndWeakContextsAreRejected() throws {
        let ctx = try makeTestContext("""
        fun sizeOf(c: Collection<*>) = c.size
        fun take(x: Any?) = 0
        fun <T> add(c: Collection<T>) = 0
        fun test(x: List<Int>) {
            val v1 = listOf()            // REJECT
            val v2 = emptyList()         // REJECT
            val v3 = setOf()             // REJECT
            val v4 = mapOf()             // REJECT
            val v5 = mutableListOf()     // REJECT
            val v6 = emptySet()          // REJECT
            val v7 = emptyMap()          // REJECT
            val v8 = mutableSetOf()      // REJECT
            val v9 = mutableMapOf()      // REJECT
            val v10 = arrayListOf()      // REJECT
            val v11 = hashSetOf()        // REJECT
            val v12 = hashMapOf()        // REJECT
            val v13 = emptyArray()       // REJECT
            sizeOf(listOf())             // REJECT
            sizeOf(emptyList())          // REJECT
            val star: List<*> = listOf() // REJECT
            listOf().size                // REJECT
            emptyList().firstOrNull()    // REJECT
            take(listOf())               // REJECT
            println(listOf())            // REJECT
            println(emptyList())         // REJECT
            add(emptyList())             // REJECT
            x == emptyList()             // REJECT
            1 in emptyList()             // REJECT
            run { println(listOf()) }    // REJECT
            listOf().let { println(it) } // REJECT
            Pair(listOf(), 1)            // REJECT
        }
        """, fromSource: true)
        try runSema(ctx)
        let inferErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-INFER"
        }
        #expect(inferErrors.count == 27, "expected one inference diagnostic per case, got: \(inferErrors)")
    }

    @Test func factoriesWithConcreteEvidenceAreAccepted() throws {
        let ctx = try makeTestContext("""
        fun ret(): List<Int> = emptyList()
        fun g(x: List<Int> = emptyList()) = x.size
        fun f(x: List<Int>) = "l"
        fun f(x: Set<Int>) = "s"
        fun take(l: List<Int>) = l.size
        class C<E>(val items: List<E>) {
            constructor() : this(emptyList())
        }
        class D<E> { fun make(): List<E> = emptyList() }
        fun test(x: List<Int>, xs: MutableList<Int>, y: List<Int>?) {
            val a: List<Int> = listOf()
            val b: List<Int> = emptyList()
            val c: Collection<Int> = emptyList()
            val s: Set<Int> = setOf()
            val m: Map<String, Int> = mapOf()
            val ml: MutableList<Int> = mutableListOf()
            val ms: MutableSet<Int> = mutableSetOf()
            val mm: MutableMap<String, Int> = mutableMapOf()
            val hm: HashMap<String, Int> = hashMapOf()
            val n: List<Nothing> = emptyList()
            val arr: Array<String> = emptyArray()
            val t1 = listOf<Int>()
            val t2 = emptyList<Int>()
            val nested: List<List<Int>> = listOf(listOf())
            val nested2: List<List<Int>> = listOf(emptyList())
            val nested3: Map<String, List<Int>> = mapOf("a" to emptyList())
            ret()
            g()
            take(emptyList())
            f(emptyList())
            C<Int>()
            D<Int>().make()
            xs.addAll(emptyList())
            x + emptyList()
            x + listOf()
            val mmm = mutableMapOf<String, List<Int>>()
            mmm["k"] = emptyList()
            y ?: emptyList()
        }
        """, fromSource: true)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func factoriesWithEvidenceAreAcceptedFromArtifact() throws {
        let ctx = try makeTestContext("""
        fun main() {
            val a: List<Int> = listOf()
            val nested: List<List<Int>> = listOf(listOf())
            val t = listOf<Int>()
            println("${a.size} ${nested.size} ${t.size}")
        }
        """, fromSource: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    private func makeTestContext(_ source: String, fromSource: Bool) throws -> CompilationContext {
        if fromSource { return makeContextFromSource(source, includeStdlib: true) }
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath, "Shared stdlib artifact must be available")
        let manifest = URL(fileURLWithPath: library).appendingPathComponent("manifest.json")
        try #require(FileManager.default.fileExists(atPath: manifest.path), "Shared stdlib artifact must have a manifest")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

@Suite
struct BareObjectCompoundAssignTests {
    @Test
    func bareObjectUsesItsUnitReturningPlusAssign() throws {
        let ctx = try kirContext(from: """
        fun mutate() { X += 1 }
        object X { operator fun plusAssign(value: Int) {} }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignments = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            guard case let .compoundAssign(_, name, _, _) = ast.arena.expr(id),
                  name == ctx.interner.intern("X")
            else { return nil }
            return id
        }
        let assignment = try #require(assignments.first)
        let receiver = try #require(sema.bindings.identifierSymbol(for: assignment))
        #expect(sema.symbols.symbol(receiver)?.kind == .object)
        let call = try #require(sema.bindings.callBinding(for: assignment))
        #expect(sema.symbols.symbol(call.chosenCallee)?.name == ctx.interner.intern("plusAssign"))
        #expect(sema.symbols.functionSignature(for: call.chosenCallee)?.returnType == sema.types.unitType)
    }

    @Test
    func bareObjectInfersExpressionBodiedPlusAssignReturnTypeBeforeUse() throws {
        let ctx = try kirContext(from: """
        fun mutate() { X += 1 }
        object X { operator fun plusAssign(value: Any) = Unit }
        """, bundledStdlibFiles: ["kotlin/Unit.kt"])

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let unit = try #require(ctx.symbol("kotlin.Unit"))
        let symbol = try #require(sema.symbols.symbol(unit))
        let file = try #require(sema.symbols.sourceFileID(for: unit))
        #expect(symbol.kind == .object)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/Unit.kt")
        #expect(ctx.sourceManager.fileCount == 2)
        #expect(ctx.stdlibSemaSnapshot == nil)
    }

    @Test
    func mutableAliasRetainsPlusAssignAndPlusAmbiguity() throws {
        let ctx = makeContextFromSource("""
        object X {
            operator fun plusAssign(value: Int) {}
            operator fun plus(value: Int): X = this
        }
        fun mutate() { var alias = X; alias += 1 }
        """, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0302" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0013" })
    }

    @Test
    func inapplicablePlusAssignFallsBackToPlusBeforeRejectingReassignment() throws {
        let ctx = makeContextFromSource("""
        object X {
            operator fun plusAssign(value: String) {}
            operator fun plus(value: Int): X = this
        }
        fun mutate() { X += 1 }
        """, includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0014" })
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0013" })
    }
}

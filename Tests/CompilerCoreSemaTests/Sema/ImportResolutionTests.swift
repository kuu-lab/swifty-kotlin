@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-4424/KUU-4509: Kotlin ranks its builtin types above user star imports,
/// but ordinary default imports below them. `import java.util.function.*`
/// must not make `Function` resolve to the SAM interface
/// `java.util.function.Function<T, R>`; `kotlin.Function<R>` wins, so the
/// two-type-argument use is rejected just like kotlinc/JVM. The same rule
/// does not lift `kotlin.collections.ArrayDeque` — under `import java.util.*`
/// the star-imported `java.util.ArrayDeque` wins, so its `poll`/`peek`
/// members resolve. An explicit single-type import still wins over the
/// default-imported classifier.
@Suite
struct DefaultImportClassifierPriorityTests {
    @Test
    func starImportDoesNotShadowKotlinFunction() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import java.util.function.*
        fun probe(): Int {
            val f: Function<Int, Int> = Function { it * 2 }
            return f.apply(3)
        }
        fun main() { println(probe()) }
        """, expecting: [.error(atLeast: true)], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(
            ctx.diagnostics.hasError,
            "expected kotlin.Function to win over java.util.function.*: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func starImportWinsOverOrdinaryDefaultClassifier() throws {
        // KUU-4509: `kotlin.collections.ArrayDeque` is an ordinary default
        // import, not a builtin type, so `import java.util.*` binds
        // `ArrayDeque` to `java.util.ArrayDeque` — its `poll`/`peek`
        // members must resolve.
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import java.util.*
        fun probe(): Int? {
            val d = ArrayDeque<Int>()
            d.addLast(1)
            d.peek()
            return d.poll()
        }
        fun main() { println(probe()) }
        """, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "expected java.util.ArrayDeque to win over the default import: \(errors)")
    }

    @Test
    func explicitImportStillWinsOverDefaultClassifier() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import java.util.function.Function
        fun probe(): Int {
            val f: Function<Int, Int> = Function { it * 2 }
            return f.apply(3)
        }
        fun main() { println(probe()) }
        """, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

/// KUU-2412: a same-package value must not hide a default-imported function call.
@Suite
struct DefaultImportedFunctionValueShadowingTests {
    @Test
    func packagePropertyDoesNotShadowDefaultImportedFunction() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kuu2322emptymap

        val emptyMap: Map<String, String> = emptyMap()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        let errorSummaries = errors.map { diagnostic in
            let path = diagnostic.primaryRange.map { ctx.sourceManager.path(of: $0.start.file) } ?? "<unknown>"
            return "\(diagnostic.code): \(diagnostic.message) at \(path)"
        }
        #expect(errors.isEmpty, Comment(rawValue: errorSummaries.joined(separator: "\n")))

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var callCount = 0
        for index in ast.arena.exprs.indices {
            let call = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(call),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .call(callee, _, _, _) = ast.arena.expr(call),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "emptyMap"
            else {
                continue
            }

            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "emptyMap"])
            callCount += 1
        }
        #expect(callCount == 1)
    }
}

@Suite
struct DefaultArgumentExpectedTypeInferenceTests {
    @Test func usesEnclosingTypeParameterAsExpectedType() throws {
        let ctx = try semaContext(from: """
        class G<T, R>(val t: T, val r: R? = null)
        class W<T>(val g: G<T, T>)
        fun <T, R> create(t: T, r: R? = null): G<T, R> = G(t, r)
        fun <T> wrap(g: G<T, T>): W<T> = W(g)
        fun <T : Any> ctor(t: T): W<T> = W(G(t))
        fun <T : Any> named(t: T): W<T> = W(g = G(t = t))
        fun <T : Any> factory(t: T): W<T> = W(create(t))
        fun <T : Any> function(t: T): W<T> = wrap(G(t))
        fun <T : Any> both(t: T): W<T> = wrap(create(t))
        fun <T : Any> directCtor(t: T): G<T, T> = G(t)
        fun <T : Any> directFunction(t: T): G<T, T> = create(t)
        fun <T> nullable(t: T): W<T> = W(G(t))
        fun concrete(): W<String> = W(G("ok"))
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test(arguments: ["W(G<T, String>(t))", "W(G(t, \"wrong\"))"])
    func preservesIncompatibleTypeArguments(expression: String) throws {
        let ctx = try semaContext(from: """
        class G<T, R>(val t: T, val r: R? = null)
        class W<T>(val g: G<T, T>)
        fun <T : Any> make(t: T): W<T> = \(expression)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let hasError = ctx.diagnostics.hasError
        #expect(hasError, "Expected an incompatible type argument")
    }

    @Test func missingExpectedTypeRemainsUninferred() throws {
        let ctx = try semaContext(from: """
        class G<T, R>(val t: T, val r: R? = null)
        fun <T : Any> make(t: T) { val result = G(t) }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: true)
        let codes = ctx.diagnostics.diagnostics.map(\.code)
        #expect(codes.contains("KSWIFTK-SEMA-INFER"))
    }
}

/// Regression coverage for a supertype-resolution gap: `bindInheritanceEdges`
/// (Sources/CompilerCore/Sema/DataFlow/Inheritance.swift) resolved an
/// unqualified supertype name against the file's own `imports` list using
/// logic that only matched an *explicit* import (`import pkg.Name` or
/// `import pkg.Name as Alias`) by its last path component. A wildcard import
/// (`import pkg.*`) carries no such name component, so a supertype visible
/// only through a wildcard import silently dropped out of `directSupertypes`
/// -- the implementing class ended up with only `kotlin.Any` recorded, even
/// though ordinary expression-level member-call resolution (built via
/// `ScopeBuilder`, a separate code path) saw the wildcard-imported type fine.
/// This produced several symptoms depending on where the missing supertype
/// edge was consulted: unresolved member-function calls through the
/// interface, "no viable overload" at expected-type constructor call sites,
/// and (unverified here) runtime failures for `as`-casts relying on the
/// vtable/itable built from `directSupertypes`.
@Suite
struct WildcardImportSupertypeResolutionTests {
    private let probeSource = """
    package probe

    interface Foo
    """

    @Test
    func testWildcardImportedInterfaceRecordedAsDirectSupertype() throws {
        let mainSource = """
        import probe.*

        class F : Foo
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let fooSym = try #require(ctx.symbol("probe.Foo"))
        let fSym = try #require(ctx.symbol("F"))

        let directSupertypes = sema.symbols.directSupertypes(for: fSym)
        #expect(
            directSupertypes.contains(fooSym),
            "F should list probe.Foo as a direct supertype via the wildcard import, got: \(directSupertypes)"
        )
    }

    @Test
    func testWildcardImportedInterfaceExpectedTypeAssignmentResolves() throws {
        let mainSource = """
        import probe.*

        fun act(f: Foo): String = "handled"

        class F : Foo

        fun useIt(): String {
            val f: Foo = F()
            return act(f)
        }
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected F() to satisfy the Foo-typed val/parameter via the wildcard import, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    /// The literal task repro: a same-named extension function declared on the
    /// wildcard-imported interface, called on an implementing class instance.
    /// This is the call shape that motivated the original (incorrect) "adjacent
    /// same-name extension functions" hypothesis -- the real defect had nothing
    /// to do with extensions or having two of them; it reproduces with exactly
    /// one, because `F`'s recorded supertypes never included `Foo` at all.
    @Test
    func testWildcardImportedInterfaceExtensionFunctionCallResolves() throws {
        let mainSource = """
        import probe.*

        fun Foo.act(): String = "handled"

        class F : Foo

        fun useIt(): String = F().act()
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected F().act() to resolve the Foo extension through the wildcard import, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testWildcardImportedInterfaceAsTypeArgumentResolves() throws {
        let mainSource = """
        import probe.*

        class Box : Comparable<Foo> {
            override fun compareTo(other: Foo): Int = 0
        }
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let comparableSym = try #require(ctx.symbol("kotlin.Comparable"))
        let boxSym = try #require(ctx.symbol("Box"))

        #expect(
            sema.symbols.directSupertypes(for: boxSym).contains(comparableSym),
            "Box should list kotlin.Comparable as a direct supertype"
        )
        let typeArgs = sema.symbols.supertypeTypeArgs(for: boxSym, supertype: comparableSym)
        #expect(
            !typeArgs.isEmpty,
            "Comparable<Foo>'s type argument should resolve through the wildcard import instead of being dropped"
        )
        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected compareTo(other: Foo) to be recognized as an override of Comparable<Foo>.compareTo, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testExplicitImportTakesPrecedenceOverWildcardImportForSameName() throws {
        let otherProbeSource = """
        package otherprobe

        interface Foo
        """
        let mainSource = """
        import probe.*
        import otherprobe.Foo

        class F : Foo
        """

        let ctx = try semaContext(from: [probeSource, otherProbeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let otherFooSym = try #require(ctx.symbol("otherprobe.Foo"))
        let probeFooSym = try #require(ctx.symbol("probe.Foo"))
        let fSym = try #require(ctx.symbol("F"))

        let directSupertypes = sema.symbols.directSupertypes(for: fSym)
        #expect(
            directSupertypes.contains(otherFooSym),
            "F should resolve Foo against the explicit import (otherprobe.Foo), got: \(directSupertypes)"
        )
        #expect(
            !directSupertypes.contains(probeFooSym),
            "F should not also pick up probe.Foo from the wildcard import once the explicit import matches, got: \(directSupertypes)"
        )
    }
}

/// KUU-4345: the primitive member probe surfaces `kotlin`/`kotlin.ranges`/
/// `kotlin.text` package extensions as pseudo-members. A user-declared
/// extension in the current package is a nearer scope tier and must win
/// overload resolution over those default-import extensions.
@Suite
struct UserExtensionStdlibPriorityTests {
    private let userExtension = """
    package probe

    class BD

    fun Long.toBigDecimal(): BD = BD()

    fun useIt(x: Long): BD = x.toBigDecimal()
    """

    private let bundledOnly = """
    package probe

    fun useIt(x: Long) = x.toBigDecimal()
    """

    private let inapplicableUserExtension = """
    package probe

    fun Long.toBigDecimal(x: Int): String = "user"

    fun useIt(x: Long) = x.toBigDecimal()
    """

    /// KUU-4476: kotlin-result's zero-argument
    /// `Iterable<Result<V, E>>.partition()` shares its name with the bundled
    /// `partition(predicate)` collection HOF. The result must stay
    /// `Pair<List<V>, List<E>>` after ordinary overload resolution.
    private let userPartitionExtension = """
    package probe

    fun <V, E> Iterable<Pair<V, E>>.partition(): Pair<List<V>, List<E>> = Pair(listOf(), listOf())

    fun useIt(): Int {
        val (a, b) = listOf(1 to "x").partition()
        return a.size + b.size
    }
    """

    private func chosenCallees(
        named name: String,
        in ctx: CompilationContext
    ) throws -> [SemanticSymbol] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var result: [SemanticSymbol] = []
        for index in ast.arena.exprs.indices {
            let call = ExprID(rawValue: Int32(index))
            let matches: Bool
            switch ast.arena.expr(call) {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee) else {
                    continue
                }
                matches = ctx.interner.resolve(calleeName) == name
            case let .memberCall(_, calleeName, _, _, _):
                matches = ctx.interner.resolve(calleeName) == name
            default:
                continue
            }
            guard matches else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            result.append(try #require(sema.symbols.symbol(chosen)))
        }
        return result
    }

    @Test
    func userExtensionShadowsBundledStdlibExtension() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [userExtension], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let callees = try chosenCallees(named: "toBigDecimal", in: ctx)
        #expect(callees.count == 1)
        #expect(
            callees.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                == ["probe", "toBigDecimal"],
            "toBigDecimal resolved to \(callees.first?.fqName ?? [])"
        )
    }

    @Test
    func bareModeDoesNotInventBigDecimalNominal() throws {
        let ctx = try semaContext(from: "fun probe(value: String): String = value", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let decimalName = ["java", "math", "BigDecimal"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupNominal(fqName: decimalName) == nil)
        #expect(sema.types.stringClassSymbol != nil)
    }

    @Test
    func bundledStdlibExtensionStillResolvesWithoutUserDeclaration() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [bundledOnly], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let decimalName = ["java", "math", "BigDecimal"].map(ctx.interner.intern)
        let decimal = try #require(sema.symbols.lookupNominal(fqName: decimalName))
        let decimalInfo = try #require(sema.symbols.symbol(decimal))
        #expect(decimalInfo.kind == .class)
        #expect(!decimalInfo.flags.contains(.synthetic))

        let callees = try chosenCallees(named: "toBigDecimal", in: ctx)
        #expect(callees.count == 1)
        #expect(
            callees.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                == ["kotlin", "toBigDecimal"],
            "toBigDecimal resolved to \(callees.first?.fqName ?? [])"
        )
    }

    /// kotlinc keeps resolving lower tiers when the nearer declaration is
    /// inapplicable to the call, so an arity-mismatched user extension must
    /// not hide the bundled `kotlin.Long.toBigDecimal()`.
    @Test
    func inapplicableUserExtensionDoesNotShadowBundledStdlibExtension() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [inapplicableUserExtension], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let callees = try chosenCallees(named: "toBigDecimal", in: ctx)
        #expect(callees.count == 1)
        #expect(
            callees.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                == ["kotlin", "toBigDecimal"],
            "toBigDecimal resolved to \(callees.first?.fqName ?? [])"
        )
    }

    /// Ordinary overload resolution must select the user-declared
    /// zero-argument `partition` extension and keep its `Pair` result type
    /// instead of degrading to Any (KUU-4476).
    @Test
    func userPartitionExtensionKeepsPairResultType() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [userPartitionExtension], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let callees = try chosenCallees(named: "partition", in: ctx)
        #expect(callees.count == 1)
        #expect(
            callees.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                == ["probe", "partition"],
            "partition resolved to \(callees.first?.fqName ?? [])"
        )
    }
}

@Suite
struct UserCollectionClassResolutionTests {
    /// KUU-1939: an invisible user constructor must not fall back to a stdlib constructor.
    @Test(arguments: ["HashSet", "LinkedHashSet", "HashMap", "LinkedHashMap"])
    func privateUserCollectionConstructorRemainsInvisible(name: String) throws {
        let parameters = name.hasSuffix("Set") ? "T" : "K, V"
        let arguments = name.hasSuffix("Set") ? "Int" : "String, Int"
        let ctx = try semaContext(
            from: """
        package mypkg
        class \(name)<\(parameters)> private constructor()
        fun make() = \(name)<\(arguments)>()
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0040", atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0040"
        }, "Expected inaccessible user constructor: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ImportedNestedSupertypeCollisionTests {
    @Test
    func rootDeclarationsDoNotShadowBundledCoroutineImports() throws {
        let ctx = try semaContext(from: """
        class Key(val id: Int) {}
        class Element {}
        """, includeStdlib: true)

        #expect(
            ctx.errorDiagnostics.isEmpty,
            "Root declarations must not shadow imported coroutine types in bundled source: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let key = try #require(
            sema.symbols.lookupAll(fqName: ["kotlin", "coroutines", "CoroutineContext", "Key"].map(interner.intern))
                .first(where: { sema.symbols.symbol($0)?.kind == .interface })
        )
        let element = try #require(
            sema.symbols.lookupAll(fqName: ["kotlin", "coroutines", "CoroutineContext", "Element"].map(interner.intern))
                .first(where: { sema.symbols.symbol($0)?.kind == .interface })
        )
        let abstractKey = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "coroutines", "AbstractCoroutineContextKey"].map(interner.intern))
        )
        let abstractElement = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "coroutines", "AbstractCoroutineContextElement"].map(interner.intern))
        )

        #expect(sema.symbols.directSupertypes(for: abstractKey).contains(key))
        #expect(sema.symbols.directSupertypes(for: abstractElement).contains(element))
    }
}

@Suite
struct ImportedMemberShadowedOwnerTests {
    // KUU-4251
    @Test func importedMemberTypeParametersNormalizeAgainstImportedOwner() throws {
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let sources = [
            """
            package kotlinx.coroutines.channels

            import kotlinx.coroutines.*

            public interface ProducerScope<in E> : CoroutineScope, SendChannel<E> {
                public val channel: SendChannel<E>
            }
            """,
            """
            package kotlinx.coroutines.flow

            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.*

            internal fun CoroutineScope.fixedPeriodTicker(): ReceiveChannel<Unit> {
                return produce(capacity = 0) {
                    channel.send(Unit)
                }
            }
            """
        ]
        let context = try semaContext(from: sources, includeStdlib: true, stdlibLibraryPath: library)
        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
    }
}

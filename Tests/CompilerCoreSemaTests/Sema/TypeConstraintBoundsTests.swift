@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

private struct MissingFunctionDeclaration: Error, CustomStringConvertible {
    let name: String

    var description: String {
        "Missing function declaration: \(name)"
    }
}

private struct MissingClassDeclaration: Error, CustomStringConvertible {
    let name: String

    var description: String {
        "Missing class declaration: \(name)"
    }
}

@Suite
struct TypeConstraintBoundsTests {

    @Test
    func nullableTypeArgumentsSatisfyImplicitAndNullableUpperBounds() throws {
        let ctx = try semaContext(from: """
        fun <T> identity(value: T): T = value
        fun <T : Any?> nullableBound(value: T): T = value
        class Box<T>(val value: T) {
            fun <U> echo(value: U): U = value
        }
        fun probe() {
            val explicit: Int? = identity<Int?>(null)
            val inferred: Int? = identity(null)
            val nullable: Int? = nullableBound<Int?>(null)
            val box = Box<Int?>(null)
            val member: String? = box.echo<String?>(null)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T : Base> probe(x: T?): Base = x",
        "fun <T : Base> probe(x: T?): Base { val value: Base = x; return value }",
        "fun <T : Base> probe(x: T?): Base = take(x)",
        "fun <U : Base, T : U> probe(x: T?): Base = x",
        "fun <U : Base, T : U> probe(x: T?): U = x",
        "fun <T : Base> probe(x: Cov<T?>): Cov<Base> = x",
    ])
    func explicitNullableUseSiteDoesNotInheritNonNullDeclaredBound(source: String) throws {
        let ctx = try semaContext(from: """
        open class Base
        class Cov<out T>
        fun take(x: Base): Base = x
        \(source)
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func nullableBoundConversionsAndSmartCastsRemainAvailable() throws {
        let ctx = try semaContext(from: """
        open class Base
        class Cov<out T>
        fun <T : Base> witness(x: T): Base = x
        fun <T : Base?> nullableBound(x: T): Base? = x
        fun <U : Base, T : U> transitive(x: T): Base = x
        fun <T : Base> nullable(x: T?): Base? = x
        fun <T : Base> smart(x: T?): Base? = if (x != null) x else null
        fun <T : Base> asserted(x: T?): Base = x!!
        fun <T : Base> projected(x: Cov<T?>): Cov<Base?> = x
        fun <T> identity(x: T): T = x
        fun <T : Base> inferred(x: T?): T? = identity(x)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let witness = try #require(ctx.symbol("witness"))
        let signature = try #require(sema.symbols.functionSignature(for: witness))
        let parameter = try #require(signature.parameterTypes.first)
        let nullable = sema.types.makeNullable(parameter)
        #expect(!sema.types.isSubtype(nullable, signature.returnType))
        #expect(sema.types.isSubtype(nullable, sema.types.makeNullable(signature.returnType)))
    }

    @Test
    func whereClauseUpperBoundsApplyToFunctionBodySubtypeChecks() throws {
        let source = """
        open class Base

        fun <T> assign(x: T) where T : Base {
            val base: Base = x
            val nested: () -> Base = { x }
        }

        fun <T : Base> assignInline(x: T) {
            val base: Base = x
            val nested: () -> Base = { x }
        }

        fun <T> explicitReturn(x: T): Base where T : Base = x
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Got diagnostics: \(ctx.diagnostics.diagnostics.map { ($0.code, $0.message) })"
        )

        let sema = try #require(ctx.sema)
        let baseSymbol = try #require(ctx.symbol("Base"))
        let baseType = sema.types.make(.classType(ClassType(classSymbol: baseSymbol)))
        let function = try #require(ctx.symbol("assign"))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        let parameter = try #require(signature.typeParameterSymbols.first)
        #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [baseType])

        let unbounded = try semaContext(
            from: """
        open class Base
        fun <T> assign(x: T) {
            val base: Base = x
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)],
            includeStdlib: false
        )
        #expect(unbounded.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0468"
        }, "Got diagnostics: \(unbounded.diagnostics.diagnostics.map { ($0.code, $0.message) })")
    }

    @Test
    func classWhereClauseOnFollowingLineKeepsTopLevelDeclarationBoundary() throws {
        let source = """
        interface Base<out T> { val value: T }
        interface FirstBound
        interface SecondBound
        class Multiple<T>(override val value: T) : Base<T>
            where T : FirstBound, T : SecondBound
        class Following
        """

        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Got diagnostics: \(ctx.diagnostics.diagnostics.map { ($0.code, $0.message) })"
        )

        let ast = try #require(ctx.ast)
        let file = try #require(ast.files.first)
        func classDecl(named targetName: String) throws -> ClassDecl {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .classDecl(classDecl) = decl,
                      ctx.interner.resolve(classDecl.name) == targetName
                else {
                    continue
                }
                return classDecl
            }
            throw MissingClassDeclaration(name: targetName)
        }

        let multiple = try classDecl(named: "Multiple")
        #expect(multiple.typeParams.first?.upperBounds.count == 2)
        let following = try classDecl(named: "Following")
        #expect(multiple.range.end.offset <= following.range.start.offset)
    }

    @Test(arguments: [
        "fun <T : Any> bounded(value: T): T = value",
        "fun <T> bounded(value: T): T where T : Any = value",
    ])
    func nullableTypeArgumentsStillViolateExplicitNonNullBounds(declaration: String) throws {
        let ctx = try semaContext(from: """
        \(declaration)
        fun probe() = bounded<Int?>(null)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func nullableExpectedTypeInfersNonNullComparableBound() throws {
        let ctx = try semaContext(from: """
        fun <T : Comparable<T>> select(element: () -> T): T? = element()
        fun unsignedValue(): UInt? = select { 1u }
        fun signedValue(): Int? = select { 1 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func testTypeConstraintBoundsSema() throws {
        let sources: [String] = [
            // upperBoundViolationEmitsBoundDiagnostic
            """
            package sample0
                    class Plain

                    fun <T : Comparable<T>> maxItem(a: T, b: T): T = if (a > b) a else b

                    fun usePlain(): Plain = maxItem(Plain(), Plain())

            """,

            // conflictingClassUpperBoundsEmitsDiagnostic
            """
            package sample1
                    fun <T> conflicting(a: T, b: T): T where T : Int, T : String = a

            """,

            // conflictingUserClassUpperBoundsEmitsDiagnostic
            """
            package sample2
                    class Foo
                    class Bar

                    fun <T> conflicting(x: T): T where T : Foo, T : Bar = x

            """,

            // conflictingUpperBoundsOnClassTypeParameterEmitsDiagnostic
            """
            package sample3
                    class Box<T> where T : Int, T : String

            """,

            // interfaceAndAnyUpperBoundsEmitNoDiagnostic
            """
            package sample4
                    fun <T> processItem(v: T): String where T : Comparable<T>, T : Any = v.toString()

            """,

            // subtypeRelatedClassUpperBoundsEmitNoDiagnostic
            """
            package sample5
                    open class Base
                    class Derived : Base()

                    fun <T> f(x: T): T where T : Base, T : Derived = x

            """,

            // subtypeRelatedClassUpperBoundsOnClassTypeParameterEmitNoDiagnostic
            """
            package sample6
                    open class Base
                    class Derived : Base()

                    class Box<T> where T : Base, T : Derived

            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // upperBoundViolationEmitsBoundDiagnostic
            do {
                let samplePath = paths[0]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertHasDiagnostic("KSWIFTK-SEMA-BOUND", in: sampleDiags)
            }
            // conflictingClassUpperBoundsEmitsDiagnostic
            do {
                let samplePath = paths[1]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertHasDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }
            // conflictingUserClassUpperBoundsEmitsDiagnostic
            do {
                let samplePath = paths[2]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertHasDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }
            // conflictingUpperBoundsOnClassTypeParameterEmitsDiagnostic
            do {
                let samplePath = paths[3]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertHasDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }
            // interfaceAndAnyUpperBoundsEmitNoDiagnostic
            do {
                let samplePath = paths[4]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertNoDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }
            // subtypeRelatedClassUpperBoundsEmitNoDiagnostic
            do {
                let samplePath = paths[5]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertNoDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }
            // subtypeRelatedClassUpperBoundsOnClassTypeParameterEmitNoDiagnostic
            do {
                let samplePath = paths[6]
                let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

                assertNoDiagnostic("KSWIFTK-SEMA-0305", in: sampleDiags)
            }

        }
    }

    @Test func whereClauseAndMultipleUpperBoundsArePreservedInAST() throws {
        let source = """
        class Animal

        fun <T : Comparable<T>> clamp(value: T, min: T, max: T): T = when {
            value < min -> min
            value > max -> max
            else -> value
        }

        fun <T> maxItem(a: T, b: T): T where T : Comparable<T> = if (a > b) a else b

        fun <T> processItem(v: T): String where T : Comparable<T>, T : Any = v.toString()

        fun <T> processItemAfterNewline(v: T): String
            where T : Comparable<T>, T : Any
            = v.toString()
        """

        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try requireTestValue(ctx.ast, "Missing AST")
        let file = try requireTestValue(ast.files.first, "Missing file")

        func function(named targetName: String) throws -> FunDecl {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .funDecl(fun) = decl,
                      ctx.interner.resolve(fun.name) == targetName
                else {
                    continue
                }
                return fun
            }
            throw MissingFunctionDeclaration(name: targetName)
        }

        let clamp = try function(named: "clamp")
        #expect(clamp.typeParams.first?.upperBounds.count == 1)

        let maxItem = try function(named: "maxItem")
        #expect(maxItem.typeParams.first?.upperBounds.count == 1)

        let processItem = try function(named: "processItem")
        #expect(processItem.typeParams.first?.upperBounds.count == 2)

        let processItemAfterNewline = try function(named: "processItemAfterNewline")
        #expect(processItemAfterNewline.typeParams.first?.upperBounds.count == 2)
    }



    // DEBT-SEMA-002 (migrated from Tests/SharedFixtures/Kotlin/error_type_inference.kt / DEBT-DIFF-006):
    // `where T : Int, T : String` combines two mutually exclusive class bounds. kotlinc 2.4.0 rejects the
    // declaration itself:
    //   error: upper bounds of 'T' have an empty intersection.
    //   error: type parameter 'T' ... has inconsistent bounds: Int, String.
    //   error: only one of the upper bounds can be a class.
    // kswiftc validates bound satisfaction at call sites (see upperBoundViolationEmitsBoundDiagnostic
    // above) and, as of this fix, also rejects an unsatisfiable declaration-site combination via
    // KSWIFTK-SEMA-0305.




    // Same check, but for two unrelated user-declared classes rather than builtin primitives —
    // exercises the `.classType` (as opposed to `.primitive`/`.stringStruct`) branch.




    // The same check applies to a class's own type parameters (registerNominalTypeParameters),
    // not just function type parameters (collectFunctionTypeParameters).




    // Guard against false positives: an interface bound plus the trivial `Any` bound (as in
    // whereClauseAndMultipleUpperBoundsArePreservedInAST's `processItem`) must not be
    // flagged — `Any` is satisfied by every type, and `Comparable<T>` is an interface, so there
    // is at most one class-kind bound here.




    // Scope boundary, intentionally not flagged: DEBT-SEMA-002 targets bounds with an empty
    // intersection (no type can satisfy both). When one class-kind bound is a subtype of the
    // other, the combination is redundant but not unsatisfiable, so it is out of scope here —
    // unlike kswiftc, real kotlinc still rejects this via a separate, stricter rule ("only one
    // of the upper bounds can be a class") that this fix does not attempt to replicate.




    // Regression pin for a pass-ordering bug: header collection (which resolves a type
    // parameter's bounds and is where this check used to fire immediately) runs before
    // `bindInheritanceEdges` (which links `Derived`'s supertype to `Base`). Checking eagerly
    // saw the two classes as unrelated in either direction and misfired here. The check is
    // now deferred to run after inheritance edges are bound (see
    // HeaderHelpers+TypeParameterBoundValidation.swift). Same scenario as
    // subtypeRelatedClassUpperBoundsEmitNoDiagnostic above, but through a class's own type
    @Test func testTypeParamWithMultipleUpperBoundsCallingExtension() throws {
        let sources = [
            """
            package sampleMultipleBounds
            fun CharSequence.isBlank(): Boolean = this.length == 0
            fun <C, R> C.ifBlank(defaultValue: () -> R): R where C : CharSequence, C : R {
                return if (isBlank()) defaultValue() else this
            }
            fun test() {
                val s: String = "test"
                s.ifBlank { "fallback" }
            }
            """
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    /// KUU-4409: local functions parse from flat statement tokens rather than
    /// a CST funDecl node, so the `where` clause between the return type and
    /// the body used to be swallowed into the return type (PARSE-0024/0020).
    @Test
    func localFunctionWhereClauseIsAccepted() throws {
        let ctx = try semaContext(from: """
        interface Marker
        fun probe() {
            fun <T> f(t: T): T where T : Comparable<T>, T : Marker = t
            fun <T> g(t: T): T
                where T : Comparable<T> {
                return t
            }
            fun <T> h(t: T) where T : Comparable<T> = t
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localFunctionWhereClauseEnforcesUpperBounds() throws {
        let ctx = try semaContext(from: """
        class NotComparable
        fun probe() {
            fun <T> f(t: T): T where T : Comparable<T> = t
            f(NotComparable())
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.severity == .error },
            "Expected a bound-constraint error, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test func unconstrainedTypeParameterArraySortResolvesWithoutBoundError() throws {
        let sources = [
            """
            fun <T> jortSort(a: Array<T>): Boolean {
                val b = a.copyOf()
                b.sort()
                b.sort(0, b.size)
                return true
            }
            """
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

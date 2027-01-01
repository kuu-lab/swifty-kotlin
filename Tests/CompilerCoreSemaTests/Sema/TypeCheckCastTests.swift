@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

// KUU-3207: kotlinc reports an impossible `is` check as
// IMPOSSIBLE_IS_CHECK_ERROR when the subject's declared type is incompatible
// with the target, and as IMPOSSIBLE_IS_CHECK_WARNING when it is impossible
// only under a smart-cast (narrowed) type. Both names must suppress
// KSWIFTK-SEMA-0415 at the matching severity; the K1 name INCOMPATIBLE_TYPES
// deliberately does not suppress it, matching kotlinc.
@Suite
struct ImpossibleIsCheckSuppressionTests {
    private func context(
        for source: String,
        expecting expected: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try semaContext(from: [source], expecting: expected, includeStdlib: true)
    }

    @Test(arguments: [
        "fun probe(x: Int): Boolean = x !is String",
        "fun probe(x: String): Boolean = x !is Int",
        "fun probe(x: Int?): Boolean = x !is String",
        "@Suppress(\"IMPOSSIBLE_IS_CHECK_WARNING\") fun probe(x: Int): Boolean = x !is String",
    ])
    func impossibleNegatedCheckReportsAlwaysTrue(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0415")], includeStdlib: false)
        let diagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415").first)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "check for instance is always 'true'.")
    }

    @Test
    func negatedCheckOnlyUnderSmartCastIsWarning() throws {
        let ctx = try semaContext(from: """
        fun probe(x: Any): Boolean = if (x is String) x !is Int else false
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0415")], includeStdlib: false)
        let diagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415").first)
        #expect(diagnostic.severity == .warning)
        #expect(diagnostic.message == "check for instance is always 'true'.")
    }

    @Test
    func negatedOverlapsAndMatchingSuppressionRemainAccepted() throws {
        let ctx = try semaContext(from: """
        fun broad(x: Any): Boolean = x !is Int
        fun number(x: Number): Boolean = x !is Double
        fun local(): Boolean { val x: Any = "a"; return x !is Int }
        @Suppress("IMPOSSIBLE_IS_CHECK_ERROR")
        fun suppressed(x: Int): Boolean = x !is String
        @Suppress("IMPOSSIBLE_IS_CHECK_WARNING")
        fun warningSuppressed(x: Any): Boolean = if (x is String) x !is Int else false
        """, includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415").isEmpty)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func impossibleIsCheckSuppressedByKotlincErrorName() throws {
        // JetBrains testData casts/kt59022.kt shape.
        let ctx = try context(for: """
            @file:Suppress("INCOMPATIBLE_TYPES", "IMPOSSIBLE_IS_CHECK_ERROR", "UNCHECKED_CAST")
            fun <T> unchecked(x: Any?) = x as T
            fun box() = unchecked<String>(null) is IntArray
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0415", in: ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map { $0.code + ": " + $0.message })")
    }

    @Test func impossibleIsCheckSuppressedOnDeclaration() throws {
        let ctx = try context(for: """
            class Box
            @Suppress("IMPOSSIBLE_IS_CHECK_ERROR")
            fun check(s: String) = s is Box
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0415", in: ctx)
    }

    @Test func impossibleIsCheckErrorWithoutSuppression() throws {
        let ctx = try context(for: """
            class Box
            fun check(s: String) = s is Box
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0415", atLeast: true)])
        let matching = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415")
        #expect(matching.count == 1, "Expected one SEMA-0415, got: \(matching)")
        #expect(matching.first?.severity == .error, "Declared-type incompatibility must stay an error: \(matching)")
    }

    @Test func incompatibleTypesNameDoesNotSuppressImpossibleIsCheck() throws {
        // kotlinc keeps INCOMPATIBLE_TYPES and IMPOSSIBLE_IS_CHECK_ERROR as
        // separate diagnostics: suppressing the K1 name alone does not hide
        // the impossible-check error.
        let ctx = try context(for: """
            @file:Suppress("INCOMPATIBLE_TYPES")
            class Box
            fun check(s: String) = s is Box
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0415", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0415", in: ctx)
    }

    @Test func impossibleIsCheckOnlyUnderNarrowedTypeIsWarning() throws {
        // `x is Int` is impossible only because `x` is smart-cast to String;
        // the declared `Any` accepts the check, so kotlinc degrades it to
        // IMPOSSIBLE_IS_CHECK_WARNING instead of the hard error.
        let ctx = try context(for: """
            fun check(x: Any) {
                if (x is String) {
                    val a = x is Int
                }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0415", atLeast: true)])
        let matching = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415")
        #expect(matching.count == 1, "Expected one SEMA-0415, got: \(matching)")
        #expect(matching.first?.severity == .warning, "Smart-cast-only incompatibility must be a warning: \(matching)")
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors.map { $0.code + ": " + $0.message })")
    }

    @Test func warningNameSuppressesWarningButNotError() throws {
        let ctx = try context(for: """
            @file:Suppress("IMPOSSIBLE_IS_CHECK_WARNING")
            fun check(x: Any) {
                if (x is String) {
                    val a = x is Int
                }
            }
            """)
        assertNoDiagnostic("KSWIFTK-SEMA-0415", in: ctx)

        // The warning-scoped name must not hide the error-severity variant.
        let errorCtx = try context(for: """
            @file:Suppress("IMPOSSIBLE_IS_CHECK_WARNING")
            class Box
            fun check(s: String) = s is Box
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0415", atLeast: true)])
        assertHasDiagnostic("KSWIFTK-SEMA-0415", in: errorCtx)
    }
}

// KUU-3453: missing imported/platform supertypes must not make valid `is` checks impossible.
@Suite
struct ImpossibleIsCheckPlatformCompatibilityTests {
    @Test
    func platformTypeChecksAreAcceptedAndLocalImpossibleCheckRemainsDiagnosed() throws {
        TestStdlibCache.shared.prepare()
        let source = """
            interface Marker
            fun check() {
                val n: Number = 5
                n is Double
                "x" is java.io.Serializable
                StringBuilder() is java.lang.Appendable
                val x: Any = "a"
                x !is Int
            }
            fun unrelated(value: String) = value is Marker
            """

        try withTemporaryFile(contents: source) { path in
            let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(ctx)

            let impossibleChecks = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0415")
            let checkLines = impossibleChecks.compactMap { diagnostic in
                diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
            }
            let errorLines: [Int] = impossibleChecks.compactMap { diagnostic -> Int? in
                guard diagnostic.severity == .error, let range = diagnostic.primaryRange else { return nil }
                return ctx.sourceManager.lineColumn(of: range.start).line
            }

            #expect(!errorLines.contains(4), "A Number value must not be rejected as incompatible with Double: \(impossibleChecks)")
            #expect(!checkLines.contains(5), "String implements java.io.Serializable on the JVM: \(impossibleChecks)")
            #expect(!checkLines.contains(6), "StringBuilder implements java.lang.Appendable on the JVM: \(impossibleChecks)")
            #expect(!checkLines.contains(8), "A negated is check must not be reported as always false: \(impossibleChecks)")
            #expect(checkLines == [10], "Only the unrelated local-interface check should be diagnosed: \(impossibleChecks)")
            #expect(errorLines == [10], "Only the unrelated local-interface check should be diagnosed: \(impossibleChecks)")
        }
    }
}

@Suite
struct CastToAnySmartCastTests {
    @Test
    func nonNullCastPreservesConcreteAndGenericTypes() throws {
        let ctx = try semaContext(from: """
        enum class E { A, B }
        enum class F { A }
        data class Box(val value: Int)

        fun <T> requireDefinitelyNotNull(value: T & Any) = value
        fun <T> generic(value: T?): T & Any {
            value as Any
            return requireDefinitelyNotNull<T>(value)
        }

        fun comparisons(value: E?, other: E?, different: F?, number: Int?, text: String?, box: Box?) {
            val before = value == other
            val differentEnums = value == different
            value as Any
            val first = value == E.A
            val reversed = E.A == value
            val same = value == value
            val erased = value == (E.B as Any)
            number as Any
            val numeric = number == 3
            text as Any
            val textual = text == "x"
            box as Any
            val nominal = box == Box(1)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableAndSafeCastsDoNotRemoveNullability() throws {
        let ctx = try semaContext(from: """
        enum class E { A }
        fun requireEnum(value: E) {}
        fun nullableCast(value: E?) {
            value as Any?
            requireEnum(value)
        }
        fun safeCast(value: E?) {
            value as? Any
            requireEnum(value)
        }
        fun unrelated(value: E?, number: Int?) = value == number
        """, expecting: [
            .error("KSWIFTK-SEMA-0473", count: 2),
            .error("KSWIFTK-SEMA-0471"),
        ], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        let codesByLine = Dictionary(grouping: errors) { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line } ?? 0
        }.mapValues { $0.map(\.code) }
        #expect(codesByLine == [5: ["KSWIFTK-SEMA-0473"], 9: ["KSWIFTK-SEMA-0473"], 11: ["KSWIFTK-SEMA-0471"]])
    }
}

@Suite
struct UncheckedCastDiagnosticTests {
    @Test(arguments: [
        ("fun <T> probe(x: Any): T = x as T", true),
        ("fun <T> probe(x: Any): T? = x as? T", true),
        ("fun <T> probe(x: Any?): T? = x as T?", true),
        ("fun <T : Any> probe(x: Any): T = x as T", true),
        ("fun <T : CharSequence> probe(x: CharSequence): T = x as T", true),
        ("fun <U, T : U> probe(x: U): T = x as T", true),
        ("fun <T : Any> probe(x: T?): T = x as T", false),
        ("fun <T> probe(x: T?): T? = x as T?", false),
        ("fun <T> probe(x: T): T? = x as? T", false),
        ("fun <U, T : U> probe(x: T): U = x as U", false),
        ("inline fun <reified T> probe(x: Any): T = x as T", false),
        ("inline fun <reified T> probe(x: Any): T? = x as? T", false),
        ("@Suppress(\"UNCHECKED_CAST\") fun <T> probe(x: Any): T = x as T", false),
        ("fun <T> probe(): T? = null as T?", false),
    ])
    func erasedTypeParameterCastWarningsUseResolvedTypes(source: String, warned: Bool) throws {
        let ctx = try semaContext(
            from: source,
            expecting: warned ? [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST")] : [],
            includeStdlib: false
        )
        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST")
        #expect(warnings.count == (warned ? 1 : 0))
        #expect(warnings.allSatisfy { $0.severity == .warning })
    }

    @Test(arguments: [
        "fun <T> probe(): T = missing as T",
        "fun probe(x: Any): Any = x as Missing",
    ])
    func erroneousCastTypesDoNotAddErasedParameterWarnings(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST").isEmpty)
    }

    @Test(arguments: [
        ("Box<Items<Int>>", "ItemBox<Int>", false),
        ("Box<Items<Int>>", "ItemBox<Long>", true),
        ("Box<Items<*>>", "ItemBox<Int>", true),
        ("Box<*>", "ItemBox<Int>", true),
        ("Box<out Items<Int>>", "ItemBox<Int>", true),
        ("Box<Items<Int?>>", "ItemBox<Int>", true),
        ("Box<Items<Int>>", "ItemBox<Int?>", true),
        ("Box<Items<Int>>", "Extended<Int, String>", true),
        ("Box<Items<Int>>", "Extended<Int, *>", false),
        ("Box<Two<Int, Long>>", "Repeated<Long>", true),
        ("Box<Two<Int, Int>>", "Repeated<Int>", false),
        ("Any", "Strings", true),
        ("Any", "UnknownItems", false),
        ("Items<String>", "Strings", false),
        ("Nothing?", "Strings?", false),
    ])
    func checksResolvedArguments(source: String, target: String, warned: Bool) throws {
        let context = try semaContext(from: """
        open class Box<T>
        class Items<T>
        class Two<A, B>
        class ItemBox<T> : Box<Items<T>>()
        class Extended<T, U> : Box<Items<T>>()
        class Repeated<T> : Box<Two<T, T>>()
        typealias Strings = Items<String>
        typealias UnknownItems = Items<*>
        fun probe(x: \(source)) = x as \(target)
        """, expecting: warned ? [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST")] : [])
        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST")
        #expect(warnings.count == (warned ? 1 : 0))
        #expect(warnings.allSatisfy { $0.severity == .warning })
    }

    @Test
    func listArgumentsInOrdinaryAndSafeCasts() throws {
        let context = try semaContext(from: """
        open class Box<T>
        class ListBox<T> : Box<List<T>>()
        typealias Strings = List<String>
        fun known(x: Box<List<Int>>) = x as? ListBox<Int>
        fun erased(x: Any) = x as? Strings
        fun knownOrdinary(x: Box<List<Int>>) = x as ListBox<Int>
        fun erasedOrdinary(x: Any) = x as Strings
        """, includeStdlib: true)
        let input = try #require(context.sourceManager.fileID(forPath: context.inputPath()))
        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST").filter {
            $0.primaryRange?.start.file == input
        }
        #expect(warnings.allSatisfy { $0.severity == .warning })
        let lines = warnings.compactMap { diagnostic in
            diagnostic.primaryRange.map { context.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(lines.sorted() == [5, 7])
    }

    @Test
    func bundledSuppressionDoesNotHideUserUncheckedCastWarnings() throws {
        let context = try semaContext(from: """
        fun cast(value: Any): List<String> = value as List<String>
        """, expecting: [.anySeverity("KSWIFTK-SEMA-UNCHECKED-CAST", atLeast: true)], includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")

        let warnings = context.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST")
        let bundledWarnings = warnings.filter {
            $0.primaryRange.map { context.sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true } == true
        }
        let userWarnings = warnings.filter {
            $0.primaryRange.map { context.sourceManager.origin(of: $0.start.file) == .user } == true
        }
        #expect(bundledWarnings.isEmpty, "\(bundledWarnings)")
        #expect(userWarnings.count == 1, "\(userWarnings)")
        #expect(userWarnings.allSatisfy { $0.severity == .warning })
    }

    @Test
    func nullableNothingCastsDoNotWarnWhileErasedValueCastsStillWarn() throws {
        let sources = [
            "fun cast(): List<Int>? = null as List<Int>?",
            "fun cast(): List<Int>? = null as? List<Int>?",
            "fun cast(value: Nothing?): List<Int>? = value as List<Int>?",
            "fun cast(): Map<String, Int>? = null as Map<String, Int>?",
            "fun cast(): List<Int> = null as List<Int>",
            "fun cast(value: Any): List<Int> = value as List<Int>",
            "fun cast(value: Any?): List<Int>? = value as List<Int>?",
            "fun cast(value: Any?): List<Int>? = value as? List<Int>?",
            "fun cast(value: Any?): List<*>? = value as List<*>?",
            "fun main() { println((null as List<Int>?).orEmpty()) }",
        ]
        let expectedWarningCounts = [0, 0, 0, 0, 1, 1, 1, 1, 0, 0]
        let packagedSources = sources.enumerated().map { "package sample\($0.offset)\n\($0.element)" }
        try withTemporaryFiles(contents: packagedSources) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(context)
            for (index, path) in paths.enumerated() {
                _ = try #require(context.sourceManager.fileID(forPath: path))
                let diagnostics = diagnosticsForPath(path, in: context)
                #expect(diagnostics.filter { $0.severity == .error }.isEmpty,
                        "Unexpected errors for \(sources[index]): \(diagnostics)")
                let warnings = diagnostics.filter { $0.code == "KSWIFTK-SEMA-UNCHECKED-CAST" }
                #expect(warnings.count == expectedWarningCounts[index],
                        "Unexpected unchecked casts for \(sources[index]): \(warnings)")
                #expect(warnings.allSatisfy { $0.severity == .warning })
            }
        }
    }
}

@Suite
struct EqualitySmartCastTests {
    private func expectClean(_ source: String, _ comment: String = "") throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(comment) got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func identityEqualityNarrowsWiderOperandInTrueBranch() throws {
        try expectClean("""
        open class Node {
            fun markPrev(prev: Any): Node {
                if (prev === this) return prev
                return Node()
            }
        }
        """)
    }

    @Test
    func identityInequalityNarrowsOnElsePath() throws {
        try expectClean("""
        open class Node {
            fun markPrev(prev: Any): Node {
                if (prev !== this) return Node()
                return prev
            }
        }
        """)
    }

    @Test
    func structuralEqualityNarrowsWiderOperand() throws {
        try expectClean("""
        open class Node
        fun markPrev(prev: Any, other: Node): Node {
            if (prev == other) return prev
            return other
        }
        """)
    }

    @Test
    func escapedBooleanNamesAreNotLiterals() throws {
        for (name, condition) in [
            ("true", "(x != null) == `true`"),
            ("false", "(x != null) != `false`"),
            ("true", "`true` == (x != null)"),
            ("false", "`false` != (x != null)"),
        ] {
            let source = """
            fun probe(x: String?, `\(name)`: Boolean): String {
                if (\(condition)) return x
                return ""
            }
            """
            let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
            let diagnostic = try #require(ctx.errorDiagnostics.first)
            let range = try #require(diagnostic.primaryRange)
            #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
        }
    }

    @Test
    func actualBooleanLiteralsStillNarrow() throws {
        try expectClean("""
        fun positive(x: String?, `true`: Boolean): String {
            if ((x != null) == true) return x
            return ""
        }
        fun negative(x: String?, `false`: Boolean): String {
            if (false != (x != null)) return x
            return ""
        }
        """)
    }

    @Test
    func unrelatedSidesDoNotNarrow() throws {
        let source = """
        open class Node
        open class Other
        fun probe(prev: Any, other: Other): Node {
            if (prev === other) return prev
            return Node()
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(
            ctx.diagnostics.hasError,
            "`prev === other` must not narrow `prev` to Node"
        )
    }

    @Test
    func branchNarrowingJoinsIntoPostIfFlowState() throws {
        // From ktor LockFreeLinkedList.markPrev: the true branch narrows `prev`
        // via `===` and the else branch via `as`; both leave `prev` at Node, so
        // the merge keeps it and `return prev` compiles.
        try expectClean("""
        class Atomic<T>(var v: T) {
            inline fun loop(action: (T) -> Unit) { action(v) }
            fun cas(a: T, b: T): Boolean = true
        }
        open class Node {
            val _prev = Atomic<Any>(this)
            fun removed(): Int = 1
            private fun findHead(): Node = this
            fun markPrev(): Node {
                _prev.loop { prev ->
                    val removedPrev = (if (prev === this) findHead() else (prev as Node)).removed()
                    if (_prev.cas(prev, removedPrev)) return prev
                }
                return this
            }
        }
        """)
    }

    @Test
    func oneSidedNarrowingDoesNotSurviveJoin() throws {
        // `prev` narrows to Node only on the true branch; after the if it is
        // still Any, so `return prev` must fail.
        let source = """
        open class Node {
            fun markPrev(prev: Any): Node {
                val x = if (prev === this) 1 else 2
                return prev
            }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "one-sided narrowing must not leak past the join")
    }
}

@Suite
struct SelfSubtypeCheckPropertyInitializerTests {
    @Test
    func narrowsThisInPropertyInitializerWhenCheckingItsOwnSubtype() throws {
        let source = """
        open class Variable {
            val lightVar: LightVariable = if (this is LightVariable) this else LightVariable()
        }

        class LightVariable() : Variable()

        fun box(): String {
            Variable()
            return "OK"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

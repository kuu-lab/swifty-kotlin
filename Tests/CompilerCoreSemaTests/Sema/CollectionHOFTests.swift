@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// KUU-834: destination HOF specials must enforce their MutableCollection and
/// MutableMap bounds before assigning contextual types to the lambda.
@Suite
struct DestinationCollectionHOFBoundsTests {
    @Test
    func rejectsDestinationsOutsideTheRequiredNominalFamily() throws {
        let ctx = makeContextFromSource("""
        fun invalidDestinations() {
            listOf(1, 2).filterTo(emptyList()) { it > 0 }
            listOf(1, 2).associateTo(mutableListOf<Int>()) { it to it * 3 }
            listOf(1, 2).filterTo(mutableMapOf<Int, Int>()) { it > 0 }
        }
        """, includeStdlib: true)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        let boundErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0473" }
        #expect(boundErrors.count == 2, "Expected a destination-bound error for each filterTo call, got: \(errors)")
        #expect(boundErrors.allSatisfy { $0.message.contains("destination has type") })
        let constraintErrors = errors.filter { $0.code == "KSWIFTK-TYPE-0001" }
        #expect(constraintErrors.count == 1, "Expected an ordinary constraint error for associateTo's non-map destination")
        let inferErrors = errors.filter { $0.code == "KSWIFTK-SEMA-INFER" }
        #expect(inferErrors.count == 1, "Expected an inference error only for the bare emptyList factory")
        #expect(errors.count == 4)
    }

    @Test
    func associateToRejectsAnUntypedFactoryFromTheWrongDestinationFamily() throws {
        let ctx = try semaContext(from: """
        fun invalidDestination() {
            listOf(1, 2).associateTo(mutableListOf()) { it to it * 3 }
        }
        """, expecting: [.error("KSWIFTK-TYPE-0001", containing: "Type constraint could not be satisfied")], includeStdlib: true)

        // Ordinary overload solving reports the impossible map bound once.
        // The failing trial does not additionally replay the factory's unfixed type argument.
        #expect(ctx.errorDiagnostics.count == 1)
    }

    @Test
    func acceptsCollectionAndMapDestinationsForTheirOverloads() throws {
        let ctx = try semaContext(from: """
        fun validDestinations() {
            listOf(1, 2).filterTo(mutableListOf()) { it > 0 }
            listOf(1, 2).associateTo(mutableMapOf<Int, Int>()) { it to it * 3 }
            mapOf(1 to 2).filterTo(mutableMapOf<Int, Int>()) { it.value > 0 }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected valid destination overloads to type-check, got: \(errors)")
    }

    /// KUU-3955: the destination bound is contravariant
    /// (`C : MutableCollection<in T>` / `M : MutableMap<in K, in V>`), so a
    /// destination whose element type is not a *supertype* of the produced
    /// element must diagnose even though it is in the right nominal family.
    @Test
    func rejectsDestinationsViolatingTheContravariantBound() throws {
        let ctx = try semaContext(from: """
        fun contravariantViolations() {
            listOf("a").filterTo(ArrayList<Int>(5)) { it.isNotEmpty() }
            listOf("a").mapTo(ArrayList<String>(5)) { it.length }
            mapOf(1 to "a").filterTo(mutableMapOf<Int, Int>()) { true }
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let boundErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.message.contains("destination has type")
        }
        #expect(boundErrors.count == 2, "Expected one contravariant bound error per list call, got: \(boundErrors)")
        #expect(boundErrors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" })
        #expect(boundErrors[0].message.contains("MutableCollection<in String>"))
        #expect(boundErrors[1].message.contains("MutableCollection<in Int>"))
        let mapBoundErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-TYPE-0001" && $0.message.contains("Conflicting bounds")
        }
        #expect(mapBoundErrors.count == 1)
        #expect(mapBoundErrors.contains { $0.message.contains("inferred String is not a subtype of") && $0.message.contains("Int") })
    }

    /// KUU-3955: destinations whose element types are supertypes of the
    /// produced element (incl. the `Any` top type and `Nothing`-seeded
    /// factories) still satisfy `MutableCollection<in T>` /
    /// `MutableMap<in K, in V>`.
    @Test
    func acceptsDestinationsWithSupertypeElements() throws {
        let ctx = try semaContext(from: """
        fun supertypeDestinations() {
            listOf("a").filterTo(ArrayList<String>(5)) { it.isNotEmpty() }
            listOf("a").filterTo(ArrayList<CharSequence>(5)) { it.isNotEmpty() }
            listOf("a").filterTo(ArrayList<Any>(5)) { it.isNotEmpty() }
            listOf("a").mapTo(mutableListOf<Any>()) { it.length }
            mapOf(1 to "a").filterTo(mutableMapOf<Any, CharSequence>()) { true }
            listOf("a").associateTo(mutableMapOf<CharSequence, Number>()) { it to it.length }
            sequenceOf("x").filterNotTo(ArrayList<CharSequence>()) { true }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected supertype destinations to type-check, got: \(errors)")
    }

    /// KUU-3955: a generic `T` destination element cannot satisfy
    /// `MutableCollection<in T>` for an unrelated concrete element; the bound
    /// still applies under type parameters.
    @Test
    func rejectsContravariantViolationUnderTypeParameters() throws {
        let ctx = try semaContext(from: """
        fun <T> genericViolation(list: List<T>, dest: ArrayList<Int>) {
            list.filterTo(dest) { true }
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let boundErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.message.contains("destination has type")
        }
        #expect(boundErrors.count == 1, "Expected one contravariant bound error, got: \(boundErrors)")
        #expect(boundErrors.allSatisfy { $0.code == "KSWIFTK-TYPE-0001" })
    }

    /// KUU-3917: `ArrayList(capacity)` has no argument that mentions its element
    /// type parameter, so the standalone pass fixed `E := Any`. The destination
    /// bound `C : MutableCollection<in T>` has to steer it back to
    /// `ArrayList<String>` — kotlinc keeps `E` in the enclosing constraint set
    /// instead, where `ArrayList<E> <: MutableCollection<in String>`
    /// contributes `String <: E`. The `values[entry.key] = list` assignment
    /// below only type-checks when `list` is `MutableList<String>`.
    @Test
    func capacityConstructorDestinationBindsElementThroughContravariantBound() throws {
        let ctx = try semaContext(
            from: """
        fun filter(entries: Set<Map.Entry<String, List<String>>>,
                   keepEmpty: Boolean,
                   predicate: (String, String) -> Boolean) {
            val values: MutableMap<String, MutableList<String>> = LinkedHashMap(entries.size)
            entries.forEach { entry ->
                val list = entry.value.filterTo(ArrayList(entry.value.size)) { predicate(entry.key, it) }
                if (keepEmpty || list.isNotEmpty()) {
                    values[entry.key] = list
                }
            }
        }
        """,
            includeStdlib: true
        )

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected the KUU-3917 reproducer to type-check, got: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(memberCallExprIDs(
            named: "filterTo",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        ).first)
        let resultType = try #require(sema.bindings.exprType(for: callID))
        guard case let .classType(classType) = sema.types.kind(of: resultType) else {
            Issue.record("Expected filterTo to return a class type, got \(sema.types.renderType(resultType))")
            return
        }
        #expect(
            classType.args == [.invariant(sema.types.stringType)],
            "Expected filterTo destination to infer ArrayList<String>, got \(sema.types.renderType(resultType))"
        )
    }

    /// The declared-type expectation participates in steering too: with the
    /// call's result contexted as `MutableCollection<Any>`, `E` is free to
    /// collapse to `Any` the same way kotlinc resolves it.
    @Test
    func declaredExpectedTypeSteersCapacityConstructorDestination() throws {
        let ctx = try semaContext(
            from: """
        fun loose() {
            val anyDestination: MutableCollection<Any> =
                listOf("a", "b").filterTo(ArrayList(1)) { it.isNotEmpty() }
        }

        fun strict() {
            val stringDestination: MutableCollection<String> =
                listOf("a", "b").filterTo(ArrayList(1)) { it.isNotEmpty() }
        }
        """,
            includeStdlib: true
        )

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected declared-type steering to type-check, got: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "filterTo", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        let expectedArgs: [[TypeArg]] = [
            [.invariant(sema.types.anyType)],
            [.invariant(sema.types.stringType)],
        ]
        for (callID, args) in zip(calls, expectedArgs) {
            let resultType = try #require(sema.bindings.exprType(for: callID))
            guard case let .classType(classType) = sema.types.kind(of: resultType) else {
                Issue.record("Expected class type, got \(sema.types.renderType(resultType))")
                continue
            }
            #expect(
                classType.args == args,
                "Unexpected inferred destination, got \(sema.types.renderType(resultType))"
            )
        }
    }

    /// KUU-4292: the aggregate destination HOFs (`associateByTo`,
    /// `associateWithTo`, `groupByTo`) bound their destination as
    /// `M : MutableMap<in K, in V>` / `M : MutableMap<in K, MutableList<V>>`,
    /// so a destination outside the `MutableMap` family or whose key/value
    /// types are not supertypes of the produced types must diagnose instead
    /// of reaching lowering.
    @Test
    func aggregateDestinationHOFsRejectInvalidDestinations() throws {
        let ctx = makeContextFromSource("""
        data class User(val name: String, val age: Int)
        fun violations(users: List<User>) {
            users.associateByTo(mutableListOf<String>()) { it.name }
            users.associateByTo(mutableMapOf<String, Int>()) { it.name }
            users.associateWithTo(mutableMapOf<String, String>()) { it.name }
            users.groupByTo(mutableListOf<String>()) { it.name }
            users.groupByTo(mutableMapOf<String, List<User>>()) { it.name }
            users.groupByTo(mutableMapOf<String, ArrayList<User>>()) { it.name }
            users.groupByTo(mutableMapOf<String, MutableList<String>>(), { it.name }, { it.age })
        }
        """, includeStdlib: true)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.filter { $0.code == "KSWIFTK-TYPE-0001" }.count == 6,
                "Expected a constraint error for each of the six incompatible destinations")
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0469" }.count == 1,
                "Expected a lambda result error for the final groupByTo value transform")
        #expect(errors.count == 7)
    }

    /// KUU-4292: valid `MutableMap` destinations — including supertyped key
    /// and value arguments, `LinkedHashMap`, deferred `mutableMapOf()`
    /// factories, and `groupByTo`'s invariant `MutableList<V>` value slot —
    /// still satisfy the aggregate destination bounds.
    @Test
    func aggregateDestinationHOFsAcceptValidDestinations() throws {
        let ctx = try semaContext(from: """
        data class User(val name: String, val age: Int)
        fun valid(users: List<User>) {
            users.associateByTo(mutableMapOf<String, Any>()) { it.name }
            users.associateByTo(mutableMapOf<Any, User>()) { it.name }
            users.associateByTo(mutableMapOf<String, Int>(), { it.name }, { it.age })
            users.associateByTo(mutableMapOf<String, Number>(), { it.name }, { it.age })
            users.associateWithTo(mutableMapOf<User, String>()) { it.name }
            users.associateWithTo(mutableMapOf<Any, Any>()) { it.name }
            users.groupByTo(mutableMapOf<String, MutableList<User>>()) { it.name }
            users.groupByTo(mutableMapOf<String, MutableList<Int>>(), { it.name }, { it.age })
            users.groupByTo(mutableMapOf<String, MutableList<Int?>>(), { it.name }, { it.age })
            users.associateByTo(mutableMapOf()) { it.name }
            users.associateByTo(mutableMapOf(), { it.name }, { it.age })
            users.associateWithTo(mutableMapOf()) { it.name }
            users.groupByTo(mutableMapOf()) { it.name }
            users.groupByTo(mutableMapOf(), { it.name }, { it.age })
            users.associateByTo(LinkedHashMap<String, Any>()) { it.name }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected valid aggregate destinations to type-check, got: \(errors)")
    }

    /// KUU-4292: bare `mutableListOf()`/`mutableMapOf()` destination factories
    /// are re-inferred under the destination bound, so the first pass's
    /// `KSWIFTK-SEMA-INFER` must not survive a successful re-inference —
    /// kotlinc accepts every call below.
    @Test
    func deferredDestinationFactoriesDoNotReportStaleInferenceErrors() throws {
        let ctx = try semaContext(from: """
        data class User(val name: String, val age: Int)
        fun deferred(users: List<User>) {
            users.mapTo(mutableListOf()) { it.name }
            users.mapIndexedTo(mutableListOf()) { _, u -> u.name }
            users.mapNotNullTo(mutableListOf()) { it.name }
            users.filterTo(mutableListOf()) { it.age > 20 }
            users.associateTo(mutableMapOf()) { it.name to it.age }
            val scores = mapOf("a" to 1, "b" to 2)
            scores.mapKeysTo(mutableMapOf()) { it.key + "!" }
            scores.mapValuesTo(mutableMapOf()) { it.value * 2 }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected deferred destination factories to type-check, got: \(errors)")
    }

    /// KUU-4308: the List-specific `*To` declarations must bound their
    /// destination as `M : MutableMap<in K, in V>` like the Iterable,
    /// Sequence, and Array overloads. A user-defined `List` subtype is not a
    /// known collection receiver, so the member-call fast path does not claim
    /// these calls and regular overload resolution binds the bundled
    /// `List<T>` declarations directly. With invariant `MutableMap<K, V>`
    /// bounds, a destination whose key/value types are supertypes of the
    /// produced types (e.g. `MutableMap<Any, Int>`) failed constraint solving
    /// even though kotlinc accepts it.
    @Test
    func customListSubtypeAcceptsSupertypeMapDestinations() throws {
        let ctx = try semaContext(from: """
        abstract class StringList : List<String>
        fun supertypeDestinations(users: StringList) {
            val d1 = mutableMapOf<Any, Int>()
            users.associateWithTo(d1) { it.length }
            val d2 = mutableMapOf<Any, String>()
            users.associateByTo(d2) { it }
            val d3 = mutableMapOf<Any, Int>()
            users.associateByTo(d3, { it }, { it.length })
            val d4 = mutableMapOf<Any, MutableList<Int>>()
            users.groupByTo(d4, { it.length % 2 }, { it.length })
            val d5 = mutableMapOf<Any, MutableList<String>>()
            users.groupByTo(d5) { it.length % 2 }
            val d6 = mutableMapOf<Any, Number>()
            users.associateTo(d6) { it to it.length }
        }
        """, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected supertype destinations on a custom List subtype to type-check, got: \(errors)")
    }

    /// KUU-4308: the `in`-projected bound still rejects a destination whose
    /// key type is not a supertype of the produced key through regular
    /// overload resolution — kotlinc reports the same call as an argument
    /// type mismatch against `MutableMap<in String, in Int>`.
    @Test
    func customListSubtypeRejectsNonSupertypeMapDestination() throws {
        let ctx = try semaContext(from: """
        abstract class StringList : List<String>
        fun violation(users: StringList) {
            users.associateWithTo(mutableMapOf<Int, Int>()) { it.length }
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let boundErrors = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-TYPE-0001"
        }
        #expect(boundErrors.count == 1, "Expected one contravariant bound error, got: \(boundErrors)")
    }

    /// The nested-constructor reinference only loosens the destination argument;
    /// the predicate keeps its declared `(T) -> Boolean` shape so the generated
    /// call still consumes a primitive Boolean (the boxed `Any?` result used to
    /// compare `!= false` as a reference and made `filterTo` retain everything).
    @Test
    func destinationPredicateKeepsBooleanReturnType() throws {
        let ctx = try semaContext(from: """
        fun pick() {
            listOf("a", "b").filterTo(ArrayList(1)) { it.length > 1 }
        }
        """, includeStdlib: true)

        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected filterTo with ArrayList destination to type-check, got: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let lambdaID = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        })
        let lambdaType = try #require(sema.bindings.exprType(for: lambdaID))
        guard case let .functionType(functionType) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected the filterTo predicate to stay a function type, got \(sema.types.renderType(lambdaType))")
            return
        }
        #expect(
            functionType.returnType == sema.types.booleanType,
            "Expected predicate return Boolean, got \(sema.types.renderType(functionType.returnType))"
        )
        #expect(
            functionType.params == [sema.types.stringType],
            "Expected predicate param String, got \(functionType.params.map { sema.types.renderType($0) })"
        )
    }
}

/// KUU-1432: every destination HOF takes exactly two arguments (destination +
/// predicate/transform lambda). The collection fast path only handled the
/// arity-2 shape, so a call at any other arity bound a result type with no
/// callee and lowered to a phantom `_filterTo`-style symbol (LINK-0001)
/// instead of reporting the missing lambda at compile time like kotlinc's
/// "no value passed for parameter". Pin that these calls now reach regular
/// overload resolution and reject at compile time.
@Suite
struct DestinationHOFRequiredLambdaTests {
    /// `call` must reject with a compile-time arity/unresolved diagnostic
    /// rather than binding a phantom callee.
    @Test(arguments: [
        "l.filterTo(mutableListOf())",
        "l.filterNotTo(mutableListOf())",
        "l.filterIndexedTo(mutableListOf())",
        "l.mapTo(mutableListOf())",
        "l.mapNotNullTo(mutableListOf())",
        "l.mapIndexedTo(mutableListOf())",
        "l.mapIndexedNotNullTo(mutableListOf())",
        "l.flatMapTo(mutableListOf())",
        "l.flatMapIndexedTo(mutableListOf())",
        "l.associateTo(mutableMapOf<Int, Int>())",
        "s.filterTo(mutableListOf())",
        "s.mapTo(mutableListOf())",
        "c.filterNotTo(mutableListOf())",
        "c.associateTo(mutableMapOf<Int, Int>())",
        "i.filterTo(mutableListOf())",
        "i.filterNotTo(mutableListOf())",
        "i.filterIndexedTo(mutableListOf())",
        "seq.filterTo(mutableListOf())",
        "seq.filterNotTo(mutableListOf())",
        "seq.filterIndexedTo(mutableListOf())",
        "seq.mapTo(mutableListOf())",
        "seq.mapNotNullTo(mutableListOf())",
        "seq.mapIndexedTo(mutableListOf())",
        "seq.mapIndexedNotNullTo(mutableListOf())",
        "seq.flatMapTo(mutableListOf())",
        "seq.flatMapIndexedTo(mutableListOf())",
        "seq.associateTo(mutableMapOf<Int, Int>())",
        "m.filterTo(mutableListOf())",
        "m.filterNotTo(mutableListOf())",
        "m.mapTo(mutableListOf())",
        "m.mapNotNullTo(mutableListOf())",
        "m.mapKeysTo(mutableMapOf<Int, Int>())",
        "m.mapValuesTo(mutableMapOf<Int, Int>())",
        "l.mapKeysTo(mutableMapOf<Int, Int>())",
        "l.mapValuesTo(mutableMapOf<Int, Int>())",
    ])
    func missingLambdaArgumentIsRejected(call: String) throws {
        let source = """
        fun probe(l: List<Int>, s: Set<Int>, c: Collection<Int>, i: Iterable<Int>, seq: Sequence<Int>, m: Map<Int, String>) {
            \(call)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 1)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 1, "Expected exactly one rejection for \(call), got \(errors)")
        // SEMA-0002 when same-named overloads exist but none accepts the
        // arity; SEMA-0024 when the name does not exist on the receiver
        // at all (e.g. mapKeysTo on List — kotlinc: unresolved reference);
        // SEMA-0480 reports the missing parameter directly (KUU-4168).
        #expect(
            ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(errors.first?.code),
            "Expected a compile-time rejection for \(call), got \(errors)"
        )
    }

    /// `filterTo()` and 3-argument destination calls are equally invalid
    /// Kotlin (arity is exactly 2 for every destination HOF); they must
    /// reject through the same path rather than lowering to a phantom callee.
    @Test
    func zeroAndThreeArgumentCallsAreRejected() throws {
        let source = """
        package probe
        fun List<Int>.mapKeysTo(marker: Int): String = "keys:" + marker
        fun List<Int>.mapValuesTo(marker: Int): String = "values:" + marker
        fun probe(l: List<Int>) {
            l.filterTo()
            l.filterNotTo(mutableListOf(), { it > 0 }, 5)
            l.mapKeysTo(mutableMapOf<Int, Int>()) { it }
            l.mapValuesTo(mutableMapOf<Int, Int>()) { it }
            val lexicalKeys: String = l.mapKeysTo(1)
            val lexicalValues: String = l.mapValuesTo(2)
        }

        fun invalidSort(badList: List<Int>, badSet: Set<Int>, badSequence: Sequence<Int>) {
            badList.sortedArrayWith { a: Int, b: Int -> a - b }
            badSet.sortedArrayWith { a: Int, b: Int -> a - b }
            badSequence.sortedArrayWith { a: Int, b: Int -> a - b }
        }

        fun List<String>.sortedArrayWith(order: (String, String) -> Int): String = "local"
        fun lexicalSort(lexicalList: List<String>): String =
            lexicalList.sortedArrayWith { a, b -> a.length - b.length }
        fun arraySort(realArray: Array<Int>, comparator: Comparator<Int>): Array<out Int> =
            realArray.sortedArrayWith(comparator)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            #expect(!errors.isEmpty, "Expected bad-arity destination calls to be rejected")
            #expect(
                errors.contains { ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains($0.code) },
                "Expected an overload rejection, got \(errors)"
            )
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
                guard case let .memberCall(_, name, _, _, _) = expression else { return false }
                return ["mapKeysTo", "mapValuesTo"].contains(ctx.interner.resolve(name))
            }
            #expect(calls.count == 4)
            for call in calls {
                guard case let .memberCall(_, name, _, args, range) = ast.arena.expr(call) else { continue }
                if args.count == 2 {
                    #expect(errors.contains { error in
                        ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                            && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                } else {
                    let binding = try #require(sema.bindings.callBinding(for: call))
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", ctx.interner.resolve(name)])
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
                }
            }

            let sortCalls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
                guard case let .memberCall(_, name, _, _, _) = expression else { return false }
                return ctx.interner.resolve(name) == "sortedArrayWith"
            }
            #expect(sortCalls.count == 5)
            for call in sortCalls {
                guard case let .memberCall(receiver, _, _, _, range) = ast.arena.expr(call),
                      case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
                else {
                    Issue.record("Expected a named receiver for sortedArrayWith")
                    continue
                }
                switch ctx.interner.resolve(receiverName) {
                case "badList", "badSet", "badSequence":
                    #expect(errors.contains { error in
                        ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                            && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                case "lexicalList":
                    #expect(!errors.contains { error in
                        error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                    let binding = try #require(sema.bindings.callBinding(for: call))
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", "sortedArrayWith"])
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
                case "realArray":
                    #expect(!errors.contains { error in
                        error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                    let binding = try #require(sema.bindings.callBinding(for: call))
                    let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "sortedArrayWith"])
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
                    #expect(binding.parameterMapping == [0: 0])
                default:
                    Issue.record("Unexpected sortedArrayWith receiver")
                }
            }
        }
    }

    /// The arity gate must not swallow legitimate calls: two-argument
    /// destination HOFs still bind, and `filterNotNullTo` (a real one-argument
    /// destination HOF outside `destinationCollectionHOFs`) keeps working.
    /// KUU-4392: argument-less destination factories (`mutableListOf()`,
    /// `mutableMapOf()`, `mutableSetOf()`, `ArrayDeque()`) must infer their
    /// element types from the enclosing `C`/`M` bound like kotlinc.
    @Test
    func wellFormedDestinationCallsStillTypeCheck() throws {
        let source = """
        fun probe(l: List<Int>, ln: List<Int?>, m: Map<Int, String>, sq: Sequence<Int?>) {
            l.filterTo(mutableListOf()) { it > 0 }
            l.filterNotTo(mutableListOf()) { it > 0 }
            l.filterIndexedTo(mutableListOf()) { index, _ -> index > 0 }
            l.mapTo(mutableListOf()) { it }
            l.flatMapTo(mutableListOf()) { listOf(it) }
            l.associateTo(mutableMapOf()) { it to it }
            m.filterTo(mutableMapOf()) { it.key > 0 }
            m.filterNotTo(mutableMapOf()) { it.key > 0 }
            m.mapKeysTo(mutableMapOf()) { it.key }
            ln.filterNotNullTo(mutableListOf())
            ln.filterNotNullTo(mutableSetOf())
            ln.filterNotNullTo(ArrayDeque())
            sq.filterNotNullTo(mutableListOf())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected well-formed destination calls to type-check, got \(errors)")
    }
}

/// KUU-1389: `Set`/`Collection`-family receivers inherit `filterTo`,
/// `filterNotTo`, and `filterIndexedTo` from `Iterable<T>` upstream, but the
/// destination-HOF arm only attempted the bundled Iterable declaration for a
/// nominal `Iterable` static type. The calls bound a result type with no
/// callee and lowered to phantom `_filterTo`-style symbols (deterministic
/// LINK-0001) — including `Map.entries`/`keys`/`values`, the documented
/// workaround for the missing `Map.filterTo(MutableCollection)` overload that
/// does not exist upstream. Pin that each call binds the bundled
/// `kotlin.collections` `Iterable` declaration.
@Suite
struct SetDestinationHOFBindingTests {
    @Test(arguments: [
        ("s.filterTo(mutableListOf()) { it > 1 }", "filterTo"),
        ("s.filterNotTo(mutableListOf()) { it > 1 }", "filterNotTo"),
        ("s.filterIndexedTo(mutableListOf()) { index, _ -> index > 0 }", "filterIndexedTo"),
        ("ms.filterTo(mutableListOf()) { it > 1 }", "filterTo"),
        ("ms.filterNotTo(mutableListOf()) { it > 1 }", "filterNotTo"),
        ("ms.filterIndexedTo(mutableListOf()) { index, _ -> index > 0 }", "filterIndexedTo"),
        ("c.filterTo(mutableListOf()) { it > 1 }", "filterTo"),
        ("c.filterNotTo(mutableListOf()) { it > 1 }", "filterNotTo"),
        ("c.filterIndexedTo(mutableListOf()) { index, _ -> index > 0 }", "filterIndexedTo"),
        ("m.entries.filterTo(mutableListOf()) { it.key > 1 }", "filterTo"),
        ("m.entries.filterNotTo(mutableListOf()) { it.key > 1 }", "filterNotTo"),
        ("m.entries.filterIndexedTo(mutableListOf()) { index, _ -> index > 0 }", "filterIndexedTo"),
        ("m.keys.filterTo(mutableListOf()) { it > 1 }", "filterTo"),
        ("m.values.filterTo(mutableListOf()) { it == \"b\" }", "filterTo"),
    ])
    func setFamilyDestinationHOFBindsBundledIterableDecl(
        call: String,
        calleeName: String
    ) throws {
        let source = """
        fun probe(s: Set<Int>, ms: MutableSet<Int>, c: Collection<Int>, m: Map<Int, String>) {
            \(call)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "Expected \(call) to type-check, got \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callID = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, callee, _, _, _) = expr else {
                return false
            }
            return ctx.interner.resolve(callee) == calleeName
        })
        let chosenCallee = try #require(
            sema.bindings.callBindings[callID]?.chosenCallee,
            "\(call) must bind a concrete callee, not a phantom symbol"
        )
        let signature = try #require(sema.symbols.functionSignature(for: chosenCallee))
        let receiverType = try #require(signature.receiverType)
        let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiverType, sema: sema))
        #expect(receiverSymbol.fqName == [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("collections"),
            ctx.interner.intern("Iterable"),
        ], "Expected \(call) to bind the bundled Iterable.\(calleeName) declaration")
    }

    /// The issue's sample form. kotlin-stdlib has no
    /// `Map.filterTo(MutableCollection)` overload — the only `Map` destination
    /// overload takes `MutableMap` — so kotlinc rejects this and KSwiftK must
    /// keep rejecting it rather than diverging from upstream.
    @Test
    func mapReceiverCollectionDestinationStaysRejected() throws {
        let source = """
        fun probe(m: Map<Int, String>) {
            m.filterTo(mutableListOf()) { it.key > 1 }
            m.filterNotTo(mutableListOf()) { it.key > 1 }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
            // Each call reports the bare-factory inference failure
            // (KSWIFTK-SEMA-INFER, KUU-4002) and the destination bound
            // mismatch — the same pair kotlinc emits.
            #expect(errors.count == 4, "Expected both Map.filter*To list-destination calls to be rejected, got \(errors)")
            #expect(
                errors.filter { $0.code == "KSWIFTK-SEMA-INFER" }.count == 2
                    && errors.filter { $0.code == "KSWIFTK-SEMA-0473" }.count == 2,
                "Expected inference + destination type-mismatch pairs, got \(errors)"
            )
        }
    }
}

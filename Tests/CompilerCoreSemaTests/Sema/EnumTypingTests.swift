#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// Regression tests for four Sema typing gaps found together:
/// enum `Comparable` bounds, common-supertype LUB, range literals as
/// `Iterable` arguments, and companion objects used as their interface type.
@Suite
struct EnumLubRangeCompanionTypingTests {
    private func semaErrors(_ source: String, allowDefaultStdlibLibrary: Bool = false) throws -> [String] {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = makeContextFromSource(source, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: allowDefaultStdlibLibrary)
        if allowDefaultStdlibLibrary { #expect(ctx.options.stdlibLibraryPath != nil) }
        try runSema(ctx)
        return ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map { "\($0.code): \($0.message)" }
    }

    @Test
    func userEnumSatisfiesComparableUpperBound() throws {
        let errors = try semaErrors("""
        enum class Color { RED, GREEN, BLUE }
        fun <T : Comparable<T>> biggest(a: T, b: T): T = if (a > b) a else b
        fun probe() {
            println(listOf(Color.BLUE, Color.RED).sorted())
            println(listOf(Color.BLUE, Color.RED).sortedDescending())
            println(listOf(Color.BLUE, Color.RED).maxOrNull())
            println(maxOf(Color.RED, Color.BLUE))
            println(biggest(Color.RED, Color.BLUE))
        }
        """, allowDefaultStdlibLibrary: true)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func lubOfSiblingsKeepsCommonInterfaceAndSuperclass() throws {
        let errors = try semaErrors("""
        interface I { fun a(): String; val p: Int }
        class X : I { override fun a() = "xa"; override val p = 1 }
        class Y : I { override fun a() = "ya"; override val p = 2 }
        open class Base { open fun n() = "base" }
        class C1 : Base() { override fun n() = "c1" }
        class C2 : Base() { override fun n() = "c2" }
        fun probe(flag: Boolean) {
            val ws = listOf(X(), Y())
            println(ws.map { it.a() })
            println(ws.map { it.p })
            println(listOf(C1(), C2()).map { it.n() })
            val pick = if (flag) X() else Y()
            println(pick.a())
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func lubPicksCovariantProjectionWhenTypeArgumentsDisagree() throws {
        // kotlinc joins `Box<Int>` and `Box<String>` as the covariant
        // `Box<out Any>` (KUU-1997), so `get()` resolves on the element type.
        let errors = try semaErrors("""
        interface Box<T> { fun get(): T }
        class IntBox : Box<Int> { override fun get() = 1 }
        class StrBox : Box<String> { override fun get() = "s" }
        fun probe() {
            val xs = listOf(IntBox(), StrBox())
            println(xs[0].get())
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func lubCovariantProjectionDoesNotLeakInvariantTypeArgument() throws {
        // Picking `Box<Int>` for the whole list would make `get()` return
        // `Int`, which is unsound; the covariant join exposes only `Any`.
        let errors = try semaErrors("""
        interface Box<T> { fun get(): T }
        class IntBox : Box<Int> { override fun get() = 1 }
        class StrBox : Box<String> { override fun get() = "s" }
        fun probe() {
            val xs = listOf(IntBox(), StrBox())
            val i: Int = xs[0].get()
            println(i)
        }
        """)
        #expect(!errors.isEmpty)
    }

    @Test
    func rangeLiteralIsAcceptedAsIterableArgument() throws {
        let errors = try semaErrors("""
        fun count(x: Iterable<Int>) = x.count()
        fun sumAll(xs: Iterable<Int>): Int { var s = 0; for (x in xs) s += x; return s }
        fun probe() {
            println(count(1..3))
            println(count(1 until 3))
            println(count(3 downTo 1))
            println(count(1..10 step 3))
            println(sumAll(1..4))
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func rangeLiteralStillRejectedForMismatchedIterableElementType() throws {
        let errors = try semaErrors("""
        fun count(x: Iterable<String>) = x.count()
        fun probe() { println(count(1..3)) }
        """)
        #expect(!errors.isEmpty)
    }

    @Test
    func companionObjectIsUsableAsItsInterfaceSupertype() throws {
        let errors = try semaErrors("""
        interface Factory<T> { fun create(): T }
        class Widget(val id: Int) {
            companion object : Factory<Widget> { override fun create() = Widget(0) }
        }
        fun <T> makeTwo(f: Factory<T>): List<T> = listOf(f.create(), f.create())
        fun probe() {
            println(makeTwo(Widget))
            val f: Factory<Widget> = Widget
            val g: Factory<Widget> = Widget.Companion
            val h = Widget
            println(f.create().id + g.create().id + h.create().id)
        }
        """)
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func companionObjectWithoutSupertypeIsNotAnInterfaceValue() throws {
        let errors = try semaErrors("""
        interface Factory { fun create(): String }
        class Widget { companion object { fun create() = "x" } }
        fun probe() { val f: Factory = Widget }
        """)
        #expect(!errors.isEmpty)
    }
}

@Suite
struct EnumCompanionCallableReferenceTests {
    @Test
    func generatedEnumValueOfDoesNotCaptureTheCompanion() throws {
        let source = """
        enum class E {
            ENTRY;
            fun label(): String = "entry"
        }

        enum class Shadowed {
            ENTRY;
            companion object {
                fun valueOf(name: String): Shadowed = ENTRY
            }
        }

        class Plain(val value: Int) {
            companion object {
                fun from(value: Int): Plain = Plain(value)
            }
        }

        fun probe() {
            val fromName: (String) -> E = E::valueOf
            val label: (E) -> String = E::label
            val custom: (String) -> Shadowed = Shadowed::valueOf
            val explicitCompanion: (String) -> Shadowed = Shadowed.Companion::valueOf
            val ordinaryCompanion: (Int) -> Plain = Plain.Companion::from
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)

            let errors = ctx.errorDiagnostics
            #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let references = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let exprID = ExprID(rawValue: Int32(index))
                guard case .callableRef? = ast.arena.expr(exprID) else { return nil }
                return exprID
            }
            try #require(references.count == 5)

            let enumType = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("E")]))
            let shadowedType = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Shadowed")]))
            let plainType = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Plain")]))
            let enumValueOf = references[0]
            let enumLabel = references[1]
            let shadowedValueOf = references[2]
            let explicitCompanionValueOf = references[3]
            let plainCompanionFrom = references[4]

            let enumValueOfType = try functionType(of: enumValueOf, sema: sema)
            #expect(enumValueOfType.params == [sema.types.stringType])
            #expect(enumValueOfType.returnType == sema.types.make(.classType(ClassType(
                classSymbol: enumType,
                args: [],
                nullability: .nonNull
            ))))
            #expect(sema.bindings.isUnboundCallableRef(enumValueOf))
            let enumValueOfTarget = try #require(sema.bindings.identifierSymbol(for: enumValueOf))
            #expect(sema.symbols.parentSymbol(for: enumValueOfTarget) == enumType)
            #expect(sema.symbols.functionSignature(for: enumValueOfTarget)?.receiverType == nil)

            let enumLabelType = try functionType(of: enumLabel, sema: sema)
            #expect(enumLabelType.params.count == 1)
            #expect(enumLabelType.returnType == sema.types.stringType)
            #expect(sema.bindings.isUnboundCallableRef(enumLabel))

            let shadowedValueOfType = try functionType(of: shadowedValueOf, sema: sema)
            #expect(shadowedValueOfType.params == [sema.types.stringType])
            #expect(shadowedValueOfType.returnType == sema.types.make(.classType(ClassType(
                classSymbol: shadowedType,
                args: [],
                nullability: .nonNull
            ))))
            #expect(sema.bindings.isUnboundCallableRef(shadowedValueOf))
            let generated = try #require(sema.bindings.identifierSymbol(for: shadowedValueOf))
            #expect(sema.symbols.parentSymbol(for: generated) == shadowedType)
            let explicit = try #require(sema.bindings.identifierSymbol(for: explicitCompanionValueOf))
            #expect(sema.symbols.parentSymbol(for: explicit) == sema.symbols.companionObjectSymbol(for: shadowedType))

            let explicitCompanionType = try functionType(of: explicitCompanionValueOf, sema: sema)
            #expect(explicitCompanionType.params == [sema.types.stringType])
            #expect(!sema.bindings.isUnboundCallableRef(explicitCompanionValueOf))

            let plainCompanionType = try functionType(of: plainCompanionFrom, sema: sema)
            #expect(plainCompanionType.params == [sema.types.make(.primitive(.int, .nonNull))])
            #expect(plainCompanionType.returnType == sema.types.make(.classType(ClassType(
                classSymbol: plainType,
                args: [],
                nullability: .nonNull
            ))))
            #expect(!sema.bindings.isUnboundCallableRef(plainCompanionFrom))
        }
    }

    @Test
    func rejectsInaccessibleAndAmbiguousCompanionOverloads() throws {
        _ = try semaContext(from: """
        enum class Hidden {
            A;
            companion object { private fun valueOf(code: Int): Hidden = A }
        }
        enum class Choice {
            A;
            companion object {
                fun valueOf(code: Int, other: Int = 0): Choice = A
                fun valueOf(code: Int, other: String = ""): Choice = A
            }
        }
        fun bad() {
            Hidden.valueOf(name = "A")
            Hidden.valueOf(1)
            Choice.valueOf(1)
            val hidden: (Int) -> Hidden = Hidden::valueOf
            val ambiguous: (Int) -> Choice = Choice::valueOf
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0002"),
            .error("KSWIFTK-SEMA-0473"),
            .error("KSWIFTK-SEMA-0003"),
            .error("KSWIFTK-SEMA-0040"),
            .error("KSWIFTK-TYPE-0001"),
        ])
    }

    private func functionType(of expression: ExprID, sema: SemaModule) throws -> FunctionType {
        let type = try #require(sema.bindings.exprType(for: expression))
        guard case let .functionType(functionType) = sema.types.kind(of: type) else {
            Issue.record("Expected a callable reference function type.")
            throw TestFailure.expectedFunctionType
        }
        return functionType
    }
}

private enum TestFailure: Error {
    case expectedFunctionType
}

// KUU-3891: the compiler-provided `.static` `E.entries` EnumEntries stub is a
// classifier-scope member, not an instance member. It must stay invisible to
// instance-typed receivers (`E.X.entries`) and to member scope during
// unqualified lookup inside the enum body — where an inherited interface
// `entries` member wins — while remaining reachable through the class-name
// receiver (`E.entries`) and through the enclosing classifier's static scope
// for unqualified references when no instance member shadows it.
@Suite
struct EnumStaticEntriesMemberLookupTests {
    /// Inside the enum body, an unqualified `entries` read is member scope:
    /// the inherited interface instance member wins over the `.static`
    /// synthetic stub (kotlinc: `fun test() = entries` returns `I.entries`).
    @Test func unqualifiedEntriesInEnumBodyPrefersInheritedInterfaceMember() throws {
        try withTemporaryFile(contents: """
        interface I { val entries: String get() = "OK" }
        enum class E : I {
            X;
            fun test() = entries
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .nameRef(name, _) = expr, ctx.interner.resolve(name) == "entries" else {
                    return nil
                }
                return ExprID(rawValue: Int32(index))
            }.first)
            let selectedSymbol = try #require(sema.bindings.identifierSymbol(for: reference))
            let interfaceEntries = try #require(sema.symbols.lookup(
                fqName: ["I", "entries"].map(ctx.interner.intern)
            ))

            #expect(selectedSymbol == interfaceEntries)
        }
    }

    /// `E.X.entries` reads through an instance receiver: the `.static` stub
    /// is not a candidate, so the inherited interface member resolves.
    @Test func instanceReceiverEntriesResolvesInterfaceMemberNotStaticStub() throws {
        try withTemporaryFile(contents: """
        interface I { val entries: String get() = "OK" }
        enum class E : I { X }
        fun read() = E.X.entries
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .memberCall(_, name, _, _, _) = expr,
                      ctx.interner.resolve(name) == "entries"
                else {
                    return nil
                }
                return ExprID(rawValue: Int32(index))
            }.first)
            let selectedSymbol = try #require(sema.bindings.identifierSymbol(for: reference))
            let interfaceEntries = try #require(sema.symbols.lookup(
                fqName: ["I", "entries"].map(ctx.interner.intern)
            ))

            #expect(selectedSymbol == interfaceEntries)
        }
    }

    /// On a plain enum, an unqualified `entries` inside the body still
    /// resolves through the enclosing classifier's static scope — the same
    /// `EnumEntries` member `E.entries` exposes (kotlinc compiles this).
    @Test func unqualifiedEntriesInPlainEnumBodyResolvesStaticStub() throws {
        try withTemporaryFile(contents: """
        enum class E {
            X;
            fun test() = entries
        }
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .nameRef(name, _) = expr, ctx.interner.resolve(name) == "entries" else {
                    return nil
                }
                return ExprID(rawValue: Int32(index))
            }.first)
            let selectedSymbol = try #require(sema.bindings.identifierSymbol(for: reference))
            let selectedInfo = try #require(sema.symbols.symbol(selectedSymbol))
            let enumSymbol = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("E")]))

            #expect(selectedInfo.flags.contains(.static),
                    "the unqualified read must resolve the enum class's `.static` entries stub")
            #expect(sema.symbols.parentSymbol(for: selectedSymbol) == enumSymbol)
        }
    }

    /// `E.X.entries` on a plain enum resolves nothing through the instance
    /// receiver — kotlinc reports `unresolved reference 'entries'`.
    @Test func instanceReceiverEntriesOnPlainEnumIsUnresolved() throws {
        try withTemporaryFile(contents: """
        enum class E { X }
        fun read() = E.X.entries
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            #expect(ctx.diagnostics.hasError,
                    "an instance-typed receiver must not reach the `.static` entries stub")
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.message.contains("entries")
            })
        }
    }

    /// A user-declared instance `val entries` keeps winning instance lookups
    /// over the synthetic stub (the KUU-3544 coexistence contract).
    @Test func userDeclaredInstanceEntriesStillWinsOverStaticStub() throws {
        try withTemporaryFile(contents: """
        enum class E(val entries: Int) { X(7) }
        fun read() = E.X.entries
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let reference = try #require(ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
                guard case let .memberCall(_, name, _, _, _) = expr,
                      ctx.interner.resolve(name) == "entries"
                else {
                    return nil
                }
                return ExprID(rawValue: Int32(index))
            }.first)
            let selectedSymbol = try #require(sema.bindings.identifierSymbol(for: reference))
            let selectedInfo = try #require(sema.symbols.symbol(selectedSymbol))

            #expect(!selectedInfo.flags.contains(.static))
            #expect(!selectedInfo.flags.contains(.synthetic),
                    "the constructor `val entries` is a user declaration, not the synthetic stub")
        }
    }
}

@Suite
struct ClassNameStaticCompanionApplicabilityTests {
    @Test func inapplicableStaticOverloadYieldsToOrdinaryCompanionMember() throws {
        let source = """
        enum class E { A, B;
            companion object {
                fun values(index: Int): E = if (index == 0) B else A
                fun values(): String = "custom"
            }
        }
        enum class F { X, Y;
            companion object Named {
                fun values(name: String): F = if (name == "Y") Y else X
            }
        }
        fun generated(): Array<E> = E.values()
        fun custom(): E = E.values(index = 0)
        fun explicit(): String = E.Companion.values()
        fun namedGenerated(): Array<F> = F.values()
        fun namedCustom(): F = F.values("Y")
        fun namedExplicit(): F = F.Named.values("Y")
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            try #require(ctx.errorDiagnostics.isEmpty, "Unexpected diagnostics: \(ctx.errorDiagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let selected = ast.arena.exprs.enumerated().compactMap { index, expression -> String? in
                guard case let .memberCall(_, name, _, _, _) = expression,
                      ctx.interner.resolve(name) == "values",
                      let binding = sema.bindings.callBindings[ExprID(rawValue: Int32(index))],
                      let symbol = sema.symbols.symbol(binding.chosenCallee),
                      let signature = sema.symbols.functionSignature(for: symbol.id)
                else { return nil }
                return symbol.fqName.map(ctx.interner.resolve).joined(separator: ".") + "/" + String(signature.parameterTypes.count)
            }.sorted()
            #expect(selected == ["E.Companion.values/0", "E.Companion.values/1", "E.values/0",
                                 "F.Named.values/1", "F.Named.values/1", "F.values/0"].sorted())
        }
    }

    @Test func noApplicableCompanionRetainsStaticDiagnostic() throws {
        try withTemporaryFile(contents: """
        enum class E { A; companion object { fun values(index: Int): E = A } }
        fun bad() = E.values("bad")
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
        }
    }
}
#endif

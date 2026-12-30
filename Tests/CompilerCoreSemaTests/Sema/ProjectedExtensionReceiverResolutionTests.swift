@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InheritedProjectedExtensionReceiverTests {
    private static let declarations = """
    open class Base<T>(val value: T)
    open class Derived<T>(value: T) : Base<T>(value)
    class Descendant<T>(value: T) : Derived<T>(value)
    class Wrapped<T>(value: T) : Base<Box<T>>(Box(value))
    class Bounded<T : CharSequence>(value: T) : Base<T>(value)
    class Fixed<T>(value: String) : Base<String>(value)
    class Box<T>(val payload: T)
    fun <T> Base<T>.snapshot(): Base<T> = this
    fun <T> Base<T>.accept(value: T): T = value
    fun <T> Base<T>.merge(other: Base<T>): Base<T> = other
    """

    @Test(arguments: [
        "fun use(box: Derived<out String>): Base<String> = box.snapshot()",
        "fun use(box: Derived<in String>): Base<String> = box.snapshot()",
        "fun use(box: Derived<*>): Base<Any?> = box.snapshot()",
        "fun use(box: Derived<out String>?): Base<String>? = box?.snapshot()",
        "fun use(box: Descendant<out String>): Base<String> = box.snapshot()",
        "fun use(box: Wrapped<out String>): Base<Box<String>> = box.snapshot()",
    ])
    func invariantResultCannotEraseCaptureWhileLiftingReceiver(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
    }

    @Test(arguments: [
        "fun use(box: Derived<out String>): Base<String> = box.snapshot<String>()",
        "fun use(a: Derived<out String>, b: Derived<out String>): Base<out String> = a.merge(b.snapshot())",
    ])
    func inheritedCaptureIsNotExplicitOrShared(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func liftingPreservesProjectedReadsWritesAndFixedArguments() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun projected(box: Derived<out String>): Base<out String> = box.snapshot()
        fun nullable(box: Derived<out String>?): Base<out String>? = box?.snapshot()
        fun inWrite(box: Derived<in String>): Any? = box.accept("value")
        fun starRead(box: Derived<*>): Any? = box.snapshot().value
        fun boundedRead(box: Bounded<*>): CharSequence = box.snapshot().value
        fun transitiveRead(box: Descendant<out String>): String = box.snapshot().value
        fun nestedRead(box: Wrapped<out String>): String = box.snapshot().value.payload
        fun fixedRead(box: Fixed<*>): Base<String> = box.snapshot()
        fun concrete(box: Derived<String>): Base<String> = box.snapshot()
        fun <T> Base<out T>.projectedRead(): T = value
        fun explicitProjection(box: Derived<out String>): String = box.projectedRead()
        fun lexical(box: Derived<out String>): String {
            fun Derived<out String>.snapshot(): String = value
            return box.snapshot()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}

@Suite
struct NestedInvariantExtensionReceiverTests {
    private static let declarations = """
    class Cell<T>(val value: T)
    class Pack<T>(val payload: T)
    class Cov<out T>(val payload: T)
    fun <T> Cell<Pack<T>>.invariantRead(): T = value.payload
    fun <T> Cell<Pack<out T>>.projectedRead(): T = value.payload
    fun <T> Cell<Pack<in T>>.consume(sample: T): Any? = value.payload
    fun <T> Cell<Cov<T>>.covariantRead(): T = value.payload
    """

    @Test(arguments: [
        "fun use(cell: Cell<Pack<out String>>): String = cell.invariantRead()",
        "fun use(cell: Cell<Pack<in String>>): Any? = cell.invariantRead()",
        "fun use(cell: Cell<Pack<*>>): Any? = cell.invariantRead()",
        "fun use(cell: Cell<Pack<String>>): String = cell.projectedRead()",
        "fun use(cell: Cell<Pack<String>>): Any? = cell.consume(\"sample\")",
    ])
    func nestedProjectionDoesNotDisappearFromInvariantReceiver(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0002"])
    }

    @Test
    func equivalentNestedProjectionAndDeclarationVarianceStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun exact(cell: Cell<Pack<String>>): String = cell.invariantRead()
        fun out(cell: Cell<Pack<out String>>): String = cell.projectedRead()
        fun inWrite(cell: Cell<Pack<in String>>): Any? = cell.consume("sample")
        fun star(cell: Cell<Pack<*>>): Any? = cell.projectedRead()
        fun redundant(cell: Cell<Cov<out String>>): String = cell.covariantRead()
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func applicableProjectedReceiverWinsAgainstInapplicableInvariantOverload() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun <T> Cell<Pack<T>>.choose(): String = "invariant"
        fun Cell<Pack<out String>>.choose(label: String = "projected"): String = label
        fun use(cell: Cell<Pack<out String>>): String = cell.choose()
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let choose = ctx.interner.intern("choose")
        let parameterCounts = sema.bindings.callBindings.values.compactMap { binding -> Int? in
            guard sema.symbols.symbol(binding.chosenCallee)?.name == choose else { return nil }
            return sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count
        }
        #expect(parameterCounts == [1])
    }
}

@Suite
struct NullableInvariantExtensionReceiverTests {
    private static let declarations = """
    class Cell<T>(val value: T)
    fun <T : Any> Cell<T?>.read(): T? = value
    """

    @Test(arguments: [
        "fun use(cell: Cell<String>): String? = cell.read()",
        "fun use(cell: Cell<out String>): String? = cell.read()",
        "fun use(cell: Cell<out String?>): String? = cell.read()",
        "fun use(cell: Cell<in String>): Any? = cell.read()",
        "fun use(cell: Cell<*>): Any? = cell.read()",
        "fun use(cell: Cell<out Nothing?>): Nothing? = cell.read()",
    ])
    func invariantNullableSlotRequiresNullInEveryPossibleArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func knownNullableArgumentsAndDeclaredCovarianceStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun invariant(cell: Cell<String?>): String? = cell.read()
        fun contravariant(cell: Cell<in String?>): Any? = cell.read()
        fun <U : Any> generic(cell: Cell<U?>): U? = cell.read()

        fun <T : Any> Cell<out T?>.projected(): T? = value
        fun projected(cell: Cell<out String?>): String? = cell.projected()
        fun lexical(cell: Cell<out String?>): String? {
            fun Cell<out String?>.read(): String? = value
            return cell.read()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}

@Suite
struct ProjectedExtensionReceiverTests {
    private static let declarations = """
    class Box<T>(val value: T)
    fun <T> Box<T>.snapshot(): Box<T> = this
    fun <T> Box<T>?.nullableSnapshot(): Box<T>? = this
    fun <T> Box<T>.accept(value: T): T = value
    fun <T> Box<T>.acceptNullable(value: T?): T? = value
    fun <T> Box<T>.acceptMany(vararg value: T): Int = value.size
    fun <T> Box<T>.merge(other: Box<T>): Box<T> = other
    """

    @Test(arguments: [
        "fun use(box: Box<out String>): Box<String> = box.snapshot()",
        "fun use(box: Box<in String>): Box<String> = box.snapshot()",
        "fun use(box: Box<*>): Box<Any?> = box.snapshot()",
        "fun use(box: Box<out String>?): Box<String>? = box.nullableSnapshot()",
        "fun use(box: Box<out String>?): Box<String>? = box?.snapshot()",
    ])
    func invariantResultCannotExposeCapturedReceiverArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
    }

    @Test(arguments: [
        "fun use(box: Box<out String>): Any? = box.accept(\"value\")",
        "fun use(box: Box<out String>): Box<String> = box.snapshot<String>()",
        "fun use(box: Box<out String?>): Any? = box.accept(null)",
        "fun use(box: Box<*>): Any? = box.accept(null)",
        "fun use(box: Box<in String>): Any? = box.accept(null)",
        "fun use(box: Box<in String>, value: String?): Any? = box.accept(value)",
        "fun <T> use(box: Box<in T>): Any? = box.accept(null)",
        "fun use(box: Box<out String?>): Int = box.acceptMany(null)",
        "fun use(box: Box<in String>, value: Array<String?>): Int = box.acceptMany(*value)",
        "fun use(box: Box<in String>, value: Array<String?>): Int = box.acceptMany(value = value)",
    ])
    func outCaptureCannotBeWrittenOrOverriddenByTypeArgument(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test(arguments: [
        "fun use(a: Box<out String>, b: Box<out String>): Box<out String> = a.merge(b.snapshot())",
        "fun use(a: Box<*>, b: Box<*>): Box<*> = a.merge(b.snapshot())",
    ])
    func distinctProjectedReceiversDoNotShareTheirCapture(_ declaration: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-TYPE-0001"])
    }

    @Test
    func capturesPreserveReadableAndWritableBounds() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun readOut(box: Box<out String>): String = box.snapshot().value
        fun readIn(box: Box<in String>): Any? = box.snapshot().value
        fun readStar(box: Box<*>): Any? = box.snapshot().value
        fun writeIn(box: Box<in String>): Any? = box.accept("value")
        fun writeNullableIn(box: Box<in String?>, value: String?): Any? = box.accept(value)
        fun writeNullableInvariant(box: Box<String?>): String? = box.accept(null)
        fun explicitNullableOut(box: Box<out String?>): Any? = box.acceptNullable(null)
        fun explicitNullableStar(box: Box<*>): Any? = box.acceptNullable(null)
        fun bottomOut(box: Box<out String?>, value: Nothing): Any? = box.accept(value)
        fun spreadNullableIn(box: Box<in String?>, values: Array<String?>): Int = box.acceptMany(*values)
        fun spreadNullableInvariant(box: Box<String?>, values: Array<String?>): Int = box.acceptMany(*values)
        fun emptyOut(box: Box<out String?>): Int = box.acceptMany()
        fun <T> writeGenericIn(box: Box<in T>, value: T): Any? = box.accept(value)
        fun <T> writeGenericInvariant(box: Box<T>, value: T): T = box.accept(value)
        fun keepOut(box: Box<out String>): Box<out String> = box.snapshot()
        fun keepIn(box: Box<in String>): Box<in String> = box.snapshot()
        fun keepStar(box: Box<*>): Box<*> = box.snapshot()
        fun keepNullable(box: Box<out String>?): Box<out String>? = box.nullableSnapshot()
        fun keepInvariant(box: Box<String>): Box<String> = box.snapshot()
        fun <T> readGeneric(box: Box<out T>): T = box.snapshot().value
        fun <T> keepSharedVariable(a: Box<T>, b: Box<T>): Box<T> = a.merge(b.snapshot())
        fun readNullableElement(box: Box<out String?>): String? = box.snapshot().value
        fun <T> Box<out T>.projectedRead(): T = value
        fun useProjectedDeclaration(box: Box<out String>): String = box.projectedRead()

        class Crate<T>(val value: T) { fun read(): T = value }
        fun nominalMethod(crate: Crate<out String>): String = crate.read()

        class Bounded<T : CharSequence>(val payload: T)
        fun <T : CharSequence> Bounded<T>.snapshot(): Bounded<T> = this
        fun boundedStar(box: Bounded<*>): CharSequence = box.snapshot().payload
        fun lexical(box: Box<out String>): String {
            fun Box<out String>.snapshot(): String = value
            return box.snapshot()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}

@Suite
struct StructuredProjectedExtensionReceiverTests {
    private static let declarations = """
    open class Cell<T>(val value: T)
    class Derived<T>(value: T) : Cell<T>(value)
    class Pack<T>(val payload: T)
    fun <T> Cell<Pack<T>>.snapshot(): Cell<Pack<T>> = this
    fun <T> Cell<Pack<T>>.read(): T = value.payload
    fun <T> Cell<out Pack<T>>.projectedRead(): T = value.payload
    fun <T> Cell<Pack<out T>>.nestedRead(): T = value.payload
    """

    @Test(arguments: [
        ("fun use(cell: Cell<out Pack<String>>): Cell<Pack<String>> = cell.snapshot()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>): String = cell.read()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>): String = cell.read<String>()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<in Pack<String>>): String = cell.read()", "KSWIFTK-SEMA-0002"),
        ("fun use(cell: Derived<out Pack<String>>): String = cell.read()", "KSWIFTK-TYPE-0001"),
        ("fun use(cell: Cell<out Pack<String>>?): String? = cell?.read()", "KSWIFTK-TYPE-0001"),
    ])
    func structuredInvariantReceiverCannotUseProjectionAsEquality(_ declaration: String, _ diagnostic: String) throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + declaration)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == [diagnostic])
    }

    @Test
    func syntheticReceiverMatchingKeepsConcreteAndGenericArgumentsDistinct() {
        let fixture = makeTypeCheckFixture()
        let types = fixture.types
        func symbol(_ name: String, kind: SymbolKind) -> SymbolID {
            let interned = fixture.interner.intern(name)
            return fixture.symbols.define(
                kind: kind, name: interned, fqName: [interned], declSite: nil, visibility: .public
            )
        }
        let t = types.make(.typeParam(TypeParamType(symbol: symbol("T", kind: .typeParameter))))
        let base = symbol("Base", kind: .class)
        let derived = symbol("Derived", kind: .class)
        let unrelated = symbol("Unrelated", kind: .class)
        types.setNominalDirectSupertypes([base], for: derived)
        func nominal(_ symbol: SymbolID, _ argument: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: symbol, args: [.invariant(argument)])))
        }
        func function(_ parameter: TypeID, _ result: TypeID) -> TypeID {
            types.make(.functionType(FunctionType(params: [parameter], returnType: result)))
        }
        func kClass(_ argument: TypeID) -> TypeID {
            types.make(.kClassType(KClassType(argument: argument)))
        }
        func matches(_ actual: TypeID, _ declared: TypeID) -> Bool {
            fixture.driver.callChecker.extensionSyntheticFallbackReceiverMatches(
                callSiteReceiver: actual, declaredReceiver: declared, sema: fixture.sema
            )
        }

        #expect(matches(nominal(base, types.intType), nominal(base, t)))
        #expect(matches(nominal(derived, types.intType), nominal(base, t)))
        #expect(!matches(nominal(unrelated, types.intType), nominal(base, t)))
        #expect(matches(function(types.stringType, types.intType), function(t, t)))
        #expect(!matches(function(types.stringType, types.intType), function(types.stringType, types.stringType)))
        #expect(matches(kClass(types.intType), kClass(t)))
        #expect(!matches(kClass(types.intType), kClass(types.stringType)))
    }

    @Test
    func ordinaryAndExplicitlyProjectedReceiversStillResolve() throws {
        let ctx = makeContextFromSource(Self.declarations + "\n" + """
        fun <T> ordinary(cell: Cell<Pack<T>>): T = cell.read()
        fun derived(cell: Derived<Pack<String>>): String = cell.read()
        fun projected(cell: Cell<out Pack<String>>): String = cell.projectedRead()
        fun nestedProjected(cell: Cell<Pack<out String>>): String = cell.nestedRead()
        fun independent(a: Cell<Pack<String>>, b: Cell<out Pack<String>>): String =
            a.read() + b.projectedRead()
        fun lexical(cell: Cell<out Pack<String>>): String {
            fun Cell<out Pack<String>>.read(): String = value.payload
            return cell.read()
        }
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }
}

// Exercise the generic extension resolver without a name in the Array
// candidate registries. In particular, the Array.fill-specific post-selection
// projection guard cannot make these probes pass.
@Suite
struct ProjectedArrayGenericExtensionWriteTests {
    private static let declaration = """
        fun <T> Array<T>.projectionWriteProbe(value: T): T = value
        """

    @Test(arguments: [
        "fun use(a: Array<out String>): Any? = a.projectionWriteProbe(\"value\")",
        "fun use(a: Array<out String?>): Any? = a.projectionWriteProbe(null)",
        "fun use(a: Array<*>): Any? = a.projectionWriteProbe(\"value\")",
        "fun use(a: Array<*>): Any? = a.projectionWriteProbe(null)",
        "fun use(a: Array<out String>): Any? = a.projectionWriteProbe<String>(\"value\")",
        "fun use(a: Array<in String>): Any? = a.projectionWriteProbe(7)",
    ])
    func rejectsWritesOutsideTheCapturedReceiverBound(_ use: String) throws {
        let ctx = makeContextFromSource(Self.declaration + "\n" + use, includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty)
        #expect(errors.allSatisfy {
            guard let range = $0.primaryRange else { return false }
            return ctx.sourceManager.lineColumn(of: range.start).line == 2
        })
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func invariantAndInProjectedArrayExtensionsUseTheGenericDeclaration() throws {
        let ctx = makeContextFromSource(Self.declaration + "\n" + """
            fun invariant(a: Array<String>): String = a.projectionWriteProbe("value")
            fun contravariant(a: Array<in String>): Any? = a.projectionWriteProbe("value")
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "projectionWriteProbe", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test
    func explicitlyProjectedLexicalExtensionKeepsItsReceiver() throws {
        let ctx = makeContextFromSource(Self.declaration + "\n" + """
            fun lexical(a: Array<out String>): String {
                fun Array<out String>.projectionWriteProbe(value: String): String = value
                return a.projectionWriteProbe("value")
            }
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(named: "projectionWriteProbe", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.typeParameterSymbols.isEmpty)
        let receiver = try #require(signature.receiverType)
        guard case let .classType(classType) = sema.types.kind(of: receiver),
              case .out = classType.args.first
        else {
            Issue.record("Expected the lexical Array<out String> receiver")
            return
        }
    }
}

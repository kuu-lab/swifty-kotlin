@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct InferredTopLevelPropertyForwardReferenceTests {
    // KUU-3912 (ktor-http IpParser.kt): a top-level `val` whose type is only
    // inferred used to keep its header-registered `Any?` placeholder while a
    // reader in an earlier-processed file — or earlier in the same file —
    // resolved a member on it. `kotlinc` accepts all of these shapes; the
    // safe precheck now publishes the inferred type before the reader's pass
    // runs. An explicit type annotation always avoided the issue.
    private static let libGrammar = """
    package lib
    internal class Grammar {
        fun member(input: String): Boolean = true
    }
    internal fun Grammar.ext(input: String): Boolean = true
    internal infix fun Grammar.or(other: Grammar): Grammar = this
    internal val getterInferred get() = Grammar()
    internal val initInferred = Grammar()
    internal val infixInferred = Grammar() or Grammar()
    internal val copiedInferred = initInferred
    internal val chainedGetter get() = infixInferred
    """

    private static let useGrammar = """
    package use
    import lib.*
    fun check(host: String): Boolean =
        getterInferred.member(host) && getterInferred.ext(host)
            && initInferred.member(host) && initInferred.ext(host)
            && infixInferred.member(host)
            && copiedInferred.member(host) && chainedGetter.ext(host)
    """

    @Test(arguments: [true, false])
    func getterAndInfixInferredPropertiesResolveAcrossFileOrder(consumerFirst: Bool) throws {
        let sources = consumerFirst
            ? [Self.useGrammar, Self.libGrammar]
            : [Self.libGrammar, Self.useGrammar]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the earlier-file reader to see the inferred Grammar type, got: \(ctx.diagnostics.diagnostics)"
        )
        let sema = try #require(ctx.sema)
        let grammar = try #require(ctx.symbol("lib.Grammar"))
        for name in ["getterInferred", "initInferred", "infixInferred", "copiedInferred", "chainedGetter"] {
            let property = try #require(ctx.symbol("lib.\(name)"))
            let type = try #require(sema.symbols.propertyType(for: property))
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected nominal Grammar type for \(name)")
                continue
            }
            #expect(nominal.classSymbol == grammar, "\(name)")
        }
    }

    @Test
    func sameFileUseBeforeDeclarationResolves() throws {
        let source = """
        package same
        internal class Grammar
        internal infix fun Grammar.or(other: Grammar): Grammar = this
        internal fun Grammar.match(input: String): Boolean = true
        fun hostIsIp(host: String): Boolean = SPECIAL.match(host)
        internal val SPECIAL = Grammar() or Grammar()
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected the same-file forward reference to see Grammar, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test(arguments: [true, false])
    func argumentBearingFactoryInitializerResolvesAcrossFileOrder(consumerFirst: Bool) throws {
        // `listOf("")`-style initializers bind the factory's bare type
        // parameter from the argument, so the inferred `List<String>` stays
        // visible to earlier-processed readers.
        let lib = """
        package lib
        internal val ROOT = listOf("")
        internal val ids = setOf(1, 2)
        """
        let use = """
        package use
        import lib.*
        fun size(): Int = ROOT.size + ids.size
        fun joined(): String = ROOT.joinToString()
        """
        let sources = consumerFirst ? [use, lib] : [lib, use]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected listOf/setOf initializers to publish their inferred types, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test(arguments: [true, false])
    func genericConstructorInitializerBindsTypeArgumentsAcrossFileOrder(consumerFirst: Bool) throws {
        // `Pair("k", 1)` pins both class type parameters from the constructor
        // arguments, so `p.first` is String and `p.second` is Int even for an
        // earlier-processed reader.
        let lib = """
        package lib
        internal val p = Pair("k", 1)
        internal class LocalBox<T>(val entry: T)
        internal val box = LocalBox(2)
        """
        let use = """
        package use
        import lib.*
        fun first(): String = p.first
        fun second(): Int = p.second
        fun boxed(): Int = box.entry
        """
        let sources = consumerFirst ? [use, lib] : [lib, use]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Pair(\"k\", 1) to publish Pair<String, Int>, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let pair = try #require(ctx.symbol("kotlin.Pair"))
        let property = try #require(ctx.symbol("lib.p"))
        guard case let .classType(classType) = sema.types.kind(
            of: sema.symbols.propertyType(for: property) ?? sema.types.errorType
        ) else {
            Issue.record("Expected lib.p to keep a nominal Pair type")
            return
        }
        #expect(classType.classSymbol == pair)
        #expect(classType.args.count == 2)
        guard case let .invariant(firstArg) = classType.args[0],
              case let .invariant(secondArg) = classType.args[1]
        else {
            Issue.record("Expected invariant Pair type arguments")
            return
        }
        #expect(firstArg == sema.types.stringType)
        #expect(secondArg == sema.types.intType)

        let boxSymbol = try #require(ctx.symbol("lib.LocalBox"))
        let boxProperty = try #require(ctx.symbol("lib.box"))
        let boxType = try #require(sema.symbols.propertyType(for: boxProperty))
        guard case let .classType(boxClass) = sema.types.kind(of: boxType) else {
            Issue.record("Expected the source-defined generic box type")
            return
        }
        #expect(boxClass.classSymbol == boxSymbol)
        #expect(boxClass.args == [.invariant(sema.types.intType)])
    }

    // KUU-4278 (kotlinx-datetime `LocalDateTimeFormat.kt:80` and sibling
    // `DateTimeComponents.kt:108`): `internal val ISO_DATE/ISO_TIME by lazy {
    // XFormat.build { ... } }` kept the header `Any?` placeholder for readers
    // checked before the declaring file. The safe precheck cannot prove a
    // call whose arguments include a lambda on a companion-scope receiver, so
    // the property stayed pending and `date(ISO_DATE)`/`time(ISO_TIME)` failed
    // constraint solving with KSWIFTK-SEMA-0473 even though `kotlinc` accepts
    // the module. On-demand inference now resolves the pending property when
    // the reader binds it.
    @Test(arguments: [true, false])
    func delegatedBuilderPropertiesResolveAcrossFileOrder(consumerFirst: Bool) throws {
        let lib = """
        package lib
        interface DateTimeFormat<T>
        class LocalDate
        class LocalTime

        interface WithDate {
            fun year()
            fun monthNumber()
            fun day()
        }
        interface WithTime {
            fun hour()
            fun minute()
        }

        interface DateTimeFormatBuilder {
            fun date(format: DateTimeFormat<LocalDate>)
            fun time(format: DateTimeFormat<LocalTime>)
        }

        class FormatBuilder : DateTimeFormatBuilder, WithDate, WithTime {
            override fun date(format: DateTimeFormat<LocalDate>) {}
            override fun time(format: DateTimeFormat<LocalTime>) {}
            override fun year() {}
            override fun monthNumber() {}
            override fun day() {}
            override fun hour() {}
            override fun minute() {}
        }

        class LocalDateFormat private constructor() : DateTimeFormat<LocalDate> {
            companion object {
                fun build(block: WithDate.() -> Unit): DateTimeFormat<LocalDate> {
                    FormatBuilder().block()
                    return LocalDateFormat()
                }
            }
        }

        class LocalTimeFormat private constructor() : DateTimeFormat<LocalTime> {
            companion object {
                fun build(block: WithTime.() -> Unit): LocalTimeFormat {
                    FormatBuilder().block()
                    return LocalTimeFormat()
                }
            }
        }

        internal val ISO_DATE by lazy {
            LocalDateFormat.build {
                year()
                monthNumber()
                day()
            }
        }
        internal val ISO_TIME by lazy {
            LocalTimeFormat.build {
                hour()
                minute()
            }
        }

        fun runFormat(block: DateTimeFormatBuilder.() -> Unit) {
            FormatBuilder().block()
        }
        """
        let use = """
        package use
        import lib.*
        fun buildFormats() = runFormat {
            date(ISO_DATE)
            time(ISO_TIME)
        }
        """
        let sources = consumerFirst ? [use, lib] : [lib, use]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected earlier-file readers to see the delegated formats' inferred types, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func nonInfixCallStillRequiresTheModifier() throws {
        // The precheck must not launder invalid Kotlin: `a or b` without the
        // `infix` modifier stays a normal-pass failure, so the reader still
        // reports the unresolved member instead of seeing a fabricated type.
        let source = """
        package same
        internal class Grammar
        internal fun Grammar.or(other: Grammar): Grammar = this
        internal fun Grammar.match(input: String): Boolean = true
        fun hostIsIp(host: String): Boolean = SPECIAL.match(host)
        internal val SPECIAL = Grammar() or Grammar()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0307", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0307" })
    }

    @Test
    func unknownMemberOnForwardReferenceStillReportsUnresolved() throws {
        // Inferring the property type early must not make every member name
        // resolve: a genuinely missing member keeps its SEMA-0024 diagnostic.
        let source = """
        package same
        internal class Grammar
        internal infix fun Grammar.or(other: Grammar): Grammar = this
        fun hostIsIp(host: String): Boolean = SPECIAL.missing(host)
        internal val SPECIAL = Grammar() or Grammar()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

@Suite
struct InferredOverrideReturnTypeTests {
    @Test
    func rejectsStringReturnForImplicitUnitAbstractMethod() throws {
        let ctx = try semaContext(from: """
        abstract class A { abstract fun a(); fun b() = "b" }
        class B : A() { override fun a() = "a" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(
            diagnostics.first?.message == "Override of 'a' has incompatible return type. Expected subtype of 'Unit' but found 'String'.",
            "Got: \(diagnostics.first?.message ?? "<missing diagnostic>")"
        )
    }

    @Test
    func acceptsInferredCovariantAndUnitReturns() throws {
        let ctx = try semaContext(from: """
        open class A {
            open fun value(): Any = "base"
            open fun action() {}
        }
        class B : A() {
            override fun value() = "child"
            override fun action() = Unit
        }
        """, bundledStdlibFiles: ["kotlin/Unit.kt"])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.isEmpty, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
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
    func rejectsExplicitReturnOverInferredParentReturn() throws {
        // The header check compares `String` against the parent's `anyType`
        // placeholder and passes silently; the deferred pass must re-check
        // once the inferred `Int` is published.
        let ctx = try semaContext(from: """
        open class A { open fun f() = 5 }
        class B : A() { override fun f(): String = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsMatchingExplicitReturnOverInferredParentReturn() throws {
        let ctx = try semaContext(from: """
        open class A { open fun f() = "x" }
        class B : A() { override fun f(): String = "y" }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsInferredReturnInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val p = object : B() { override fun g() = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsExplicitReturnOverInferredParentInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val q = object : B() { override fun g(): String = "s" }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsInferredReturnInsideLocalClass() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        fun f() { class L : B() { override fun g() = 1.5 } }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-OVERRIDE-RETURN", atLeast: true)], includeStdlib: false)

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-OVERRIDE-RETURN"
        }
        #expect(diagnostics.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func acceptsMatchingInferredReturnInsideObjectLiteral() throws {
        let ctx = try semaContext(from: """
        open class B { open fun g() = 5 }
        val p = object : B() { override fun g() = 7 }
        fun f() { class L : B() { override fun g() = 9 } }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct InferredCompanionReturnTypeTests {
    @Test
    func inferredClassAndInterfaceCompanionsKeepTheirTypeAndInitialization() throws {
        let source = """
        var classCompanionInitialized = false
        var interfaceCompanionInitialized = false

        class Target {
            companion object {
                init { classCompanionInitialized = true }
                const val value = 42
            }
        }

        interface Source {
            companion object {
                init { interfaceCompanionInitialized = true }
                const val value = 24
            }
        }

        fun classCompanion() = Target
        fun interfaceCompanion() = Source
        fun readClass(): Int = classCompanion().value
        fun readInterface(): Int = interfaceCompanion().value
        fun directClass(): Int = Target.value
        fun explicitClass(): Target.Companion = Target
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Got: \(errors)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        for (ownerName, functionName) in [
            ("Target", "classCompanion"),
            ("Source", "interfaceCompanion"),
        ] {
            let owner = try #require(sema.symbols.lookup(fqName: [interner.intern(ownerName)]))
            let companion = try #require(sema.symbols.companionObjectSymbol(for: owner))
            let companionType = sema.types.make(.classType(ClassType(
                classSymbol: companion,
                args: [],
                nullability: .nonNull
            )))
            let function = try #require(sema.symbols.lookup(fqName: [interner.intern(functionName)]))
            #expect(sema.symbols.functionSignature(for: function)?.returnType == companionType)
        }
        for functionName in ["readClass", "readInterface", "directClass"] {
            let function = try #require(sema.symbols.lookup(fqName: [interner.intern(functionName)]))
            #expect(sema.symbols.functionSignature(for: function)?.returnType == sema.types.intType)
        }

        let module = try #require(ctx.kir)
        for (ownerName, functionName) in [
            ("Target", "classCompanion"),
            ("Source", "interfaceCompanion"),
        ] {
            let owner = try #require(sema.symbols.lookup(fqName: [interner.intern(ownerName)]))
            let companion = try #require(sema.symbols.companionObjectSymbol(for: owner))
            let initializerName = "__companion_lazy_init_\(companion.rawValue)"
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: interner)
            #expect(body.contains { instruction in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
                return interner.resolve(callee) == initializerName
            })
        }

        let directBody = try findKIRFunctionBody(named: "directClass", in: module, interner: interner)
        let target = try #require(sema.symbols.lookup(fqName: [interner.intern("Target")]))
        let classCompanion = try #require(sema.symbols.companionObjectSymbol(for: target))
        #expect(!directBody.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return interner.resolve(callee) == "__companion_lazy_init_\(classCompanion.rawValue)"
        })

        let explicit = try #require(sema.symbols.lookup(fqName: [interner.intern("explicitClass")]))
        let inferred = try #require(sema.symbols.lookup(fqName: [interner.intern("classCompanion")]))
        #expect(sema.symbols.functionSignature(for: explicit)?.returnType ==
            sema.symbols.functionSignature(for: inferred)?.returnType)
    }
}

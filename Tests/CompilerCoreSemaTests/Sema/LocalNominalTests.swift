@testable import CompilerCore
import JVMFrontend
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct LocalNominalAnnotationTargetTests {
    @Test
    func originalLocalClassAndParameterViolationsAreRejected() throws {
        let context = try frontend(["""
        import kotlinx.serialization.*
        fun main() { @Required class Wrong(@param:Transient val value: Int) }
        """], fromSource: false)
        let errors = context.errorDiagnostics
        #expect(errors.count == 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
        #expect(errors.contains { $0.message.contains("Required") })
        #expect(errors.contains { $0.message.contains("Transient") })
    }

    @Test
    func validHeaderMemberAndUseSiteTargetsPreservePropertyMetadata() throws {
        let context = try frontend(["""
        import kotlinx.serialization.*
        @Target(AnnotationTarget.CLASS) annotation class ClassTag
        @Target(AnnotationTarget.CONSTRUCTOR) annotation class ConstructorTag
        @Target(AnnotationTarget.CONSTRUCTOR) annotation class SecondaryConstructorTag
        @Target(AnnotationTarget.VALUE_PARAMETER) annotation class ParameterTag
        @Target(AnnotationTarget.FIELD) annotation class FieldTag
        @Target(AnnotationTarget.PROPERTY_GETTER) annotation class GetterTag
        @Target(AnnotationTarget.PROPERTY_SETTER) annotation class SetterTag
        @Target(AnnotationTarget.FUNCTION) annotation class FunctionTag
        @Target(AnnotationTarget.TYPE) annotation class TypeTag
        fun valid() {
            @ClassTag class Local @ConstructorTag constructor(
                @Required val requiredValue: Int,
                @Transient val temporaryValue: Int = 2,
                @param:ParameterTag @field:FieldTag @get:GetterTag @set:SetterTag var value: Int = 1
            ) {
                @SecondaryConstructorTag constructor(@ParameterTag text: String) : this(1)
                @FunctionTag fun member(@ParameterTag input: @TypeTag Int): Int = input
            }
            Local(1).member(2)
            val literal = object { @FunctionTag fun member(@ParameterTag value: Int): Int = value }
            literal.member(3)
        }
        """], fromSource: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let local = try #require(ast.arena.decls.compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration,
                  context.interner.resolve(value.name) == "Local" else { return nil }
            return value
        }.first)
        #expect(local.annotations.map(\.name) == ["ClassTag"])
        #expect(local.primaryConstructorAnnotations.map(\.name) == ["ConstructorTag"])
        let secondary = try #require(local.secondaryConstructors.first)
        #expect(secondary.annotations.map(\.name) == ["SecondaryConstructorTag"])
        #expect(secondary.valueParams.first?.annotations.map(\.name) == ["ParameterTag"])
        let sema = try #require(context.sema)
        let owner = try #require(sema.symbols.allSymbols().first {
            $0.kind == .class && context.interner.resolve($0.name) == "Local"
        })
        let constructors = sema.symbols.allSymbols().filter {
            $0.kind == .constructor && sema.symbols.parentSymbol(for: $0.id) == owner.id
        }
        #expect(constructors.count == 2)
        let primaryConstructor = try #require(constructors.first {
            sema.symbols.functionSignature(for: $0.id)?.parameterTypes == [sema.types.intType, sema.types.intType, sema.types.intType]
        })
        let secondaryConstructor = try #require(constructors.first {
            sema.symbols.functionSignature(for: $0.id)?.parameterTypes == [sema.types.stringType]
        })
        let primaryTags = sema.symbols.annotations(for: primaryConstructor.id).map(\.annotationFQName)
        let secondaryTags = sema.symbols.annotations(for: secondaryConstructor.id).map(\.annotationFQName)
        #expect(primaryTags.contains("ConstructorTag"))
        #expect(!primaryTags.contains("SecondaryConstructorTag"))
        #expect(secondaryTags.contains("SecondaryConstructorTag"))
        #expect(!secondaryTags.contains("ConstructorTag"))
        for (name, annotation) in [("requiredValue", "Required"), ("temporaryValue", "Transient")] {
            let property = try #require(sema.symbols.allSymbols().first {
                $0.kind == .property && context.interner.resolve($0.name) == name
            })
            let records = sema.symbols.annotations(for: property.id).filter {
                $0.annotationFQName == "kotlinx.serialization." + annotation
            }
            #expect(records.count == 1)
            #expect(records.first?.factorySymbol != nil)
        }
    }

    @Test
    func invalidLocalSitesAliasesAndLexicalShadowingAreRejected() throws {
        let probes = [
            "fun bad() { @Required class Wrong }",
            "fun bad() { class Wrong @Required constructor() }",
            "fun bad() { class Wrong { @Required constructor(value: Int) {} } }",
            "fun bad() { class Wrong(@param:Required val value: Int) }",
            "fun bad() { class Wrong { constructor(@Transient value: Int) {} } }",
            "fun bad() { class Wrong { @Required fun member() {} } }",
            "fun bad() { class Wrong { fun member(@Transient value: Int) {} } }",
            "fun bad() { class Wrong(@field:Required val value: Int) }",
            "fun bad() { class Wrong(@get:Transient val value: Int) }",
            "fun bad() { class Wrong(@set:Required var value: Int) }",
            "fun bad() { class Wrong { val value: Int @Required get() = 1 } }",
            "fun bad() { val literal = object { @Required fun member() {} } }",
            "fun bad() { class Wrong { constructor(value: @Required Int) {} } }",
            "interface Base\nfun bad() { val literal = object : @Required Base {} }",
            "typealias Alias = Required\nfun bad() { class Wrong { fun member(value: @Alias Int) {} } }",
            "typealias Alias = Required\nfun bad() { @Alias class Wrong }",
            "fun bad() { @ImportedRequired class Wrong }",
            "class Outer { typealias Alias = Required; fun bad() { @Alias class Wrong } }",
            """
            @Target(AnnotationTarget.PROPERTY) annotation class Tag
            class Outer {
                @Target(AnnotationTarget.CLASS) annotation class Tag
                fun bad() { @Tag class Allowed(@param:Tag val value: Int) }
            }
            """,
            """
            @Target(AnnotationTarget.PROPERTY) annotation class Tag
            class Outer {
                @Target(AnnotationTarget.CLASS) annotation class Tag
                fun bad() {
                    class First { fun nested() { @Tag class Allowed(@param:Tag val value: Int) } }
                    First().nested()
                }
            }
            """,
        ]
        let sources = probes.enumerated().map { index, probe in
            let alias = probe.contains("ImportedRequired") ? "import kotlinx.serialization.Required as ImportedRequired" : ""
            return """
            package localprobe\(index)
            import kotlinx.serialization.*
            \(alias)
            \(probe)
            """
        }
        let context = try frontend(sources, fromSource: false)
        for (index, probe) in probes.enumerated() {
            let file = try #require(context.sourceManager.fileID(forPath: inputPath(index)))
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error && $0.primaryRange?.start.file == file }
            #expect(errors.count == 1, "\(probe): \(errors)")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }, "\(probe): \(errors)")
        }
    }

    @Test
    func speculativeBuildersAndCompanionPrechecksDoNotLoseOrDuplicateTargets() throws {
        let sources = ["""
        package builderprobe
        import kotlinx.serialization.*
        class Sink<T> { fun put(value: T) {} }
        fun <T> build(block: Sink<T>.() -> Unit): Sink<T> = Sink<T>().apply(block)
        fun bad() { val result = build { put(1); @Required class Wrong(@param:Transient val value: Int) } }
        """, """
        package companionprobe
        import kotlinx.serialization.*
        class Outer {
            companion object {
                fun bad() { @Required class Wrong }
            }
        }
        """]
        let context = try frontend(sources, fromSource: false)
        for (index, count) in [(0, 2), (1, 1)] {
            let file = try #require(context.sourceManager.fileID(forPath: inputPath(index)))
            let errors = context.diagnostics.diagnostics.filter { $0.severity == .error && $0.primaryRange?.start.file == file }
            #expect(errors.count == count, "\(errors)")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }, "\(errors)")
        }
    }

    private func inputPath(_ index: Int) -> String { "/tmp/local-nominal-annotation-target-\(index).kt" }

    private func frontend(_ sources: [String], fromSource: Bool) throws -> CompilationContext {
        let inputs = sources.indices.map(inputPath)
        let stdlib: String?
        if fromSource { stdlib = nil } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "LocalNominalAnnotationTarget", inputs: inputs, outputPath: "/tmp/local-nominal-annotation-target",
            emit: .kirDump, target: defaultTargetTriple(), stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: Dictionary(uniqueKeysWithValues: zip(inputs, sources.map { Data($0.utf8) }))).context
    }
}

@Suite
struct LocalNominalDiagnosticPreservationTests {
    @Test
    func testLocalNominalDiagnosticsSurviveSpeculativeMemberChecks() throws {
        let sources: [String] = [
            // KUU-4601: an object literal returned by an inferred local-class
            // member must keep its initializer diagnostic after the inferred
            // return check rolls back and retries.
            """
            package rollbacka

            fun probe() {
                class D {
                    val x = f()
                    fun f() = object {
                        val bad: Int = "nope"
                    }
                }
                val y = D().x
            }
            """,
            // inferClassLikeMemberTypes truncates a speculative member-function
            // check; the local class inside it must be re-checked authoritatively.
            """
            package rollbackb

            class C {
                fun f() {
                    class L {
                        val bad: Int = "nope"
                    }
                    val l = L()
                }
            }
            """,
            // The getter-only property path truncates the same speculative member
            // check before the accessor body is checked again.
            """
            package rollbackc

            class C {
                val x: Int
                    get() {
                        class L {
                            val bad: Int = "nope"
                        }
                        return 1
                    }
            }
            """,
            // Companion pre-inference truncates diagnostics for the whole class;
            // local nominals checked inside the companion still need re-checking.
            """
            package rollbackd

            class C {
                companion object {
                    fun f() {
                        class L {
                            val bad: Int = "nope"
                        }
                        val l = L()
                    }
                }
            }
            """,
            // Local typealias diagnostics inside the speculative member-function
            // window must survive the same rollback.
            """
            package rollbacke

            class C {
                fun f() {
                    typealias Bad = Missing
                    val x: Bad? = null
                }
            }
            """,
        ]

        _ = try semaContext(
            from: sources,
            expecting: [
                .error("KSWIFTK-SEMA-0468", containing: "Initializer type mismatch", count: 4),
                .error("KSWIFTK-SEMA-0025", containing: "Unresolved type 'Missing'", count: 1),
            ],
            includeStdlib: false
        )
    }

    @Test
    func testLocalNominalMemberInferredReturnsSurviveRecheck() throws {
        let source = """
        package rollbackf

        class C {
            fun f() {
                class L {
                    fun g() = "ok"
                }
                val s: String = L().g()
            }
        }
        """

        let ctx = try semaContext(from: source, expecting: [], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let localName = ctx.interner.intern("L")
        let local = try #require(sema.bindings.declSymbols.values.first {
            sema.symbols.symbol($0)?.name == localName
        })
        #expect(sema.symbols.nominalLayout(for: local) != nil)
    }

    @Test
    func testObjectLiteralInferredMemberPropertiesAreFinalBeforeMemberBodies() throws {
        let source = """
        package objectliteralinferred

        interface IntCursor {
            fun hasNext(): Boolean
            fun next(): Int
        }

        interface CursorSource {
            fun cursor(): IntCursor
        }

        class NumberBox(private val source: CursorSource) {
            fun cursor(): IntCursor = object : IntCursor {
                private val cursor = source.cursor()
                private var index = 0

                override fun hasNext(): Boolean = cursor.hasNext() && index < 3

                override fun next(): Int {
                    if (index < 0) return -1
                    val result = cursor.next() + index
                    index++
                    return result
                }
            }
        }
        """

        _ = try semaContext(from: source, expecting: [], includeStdlib: false)
    }

    @Test
    func testObjectLiteralLateinitPropertyIsValidated() throws {
        let source = """
        package objectliterallateinit

        interface IntCursor {
            fun hasNext(): Boolean
        }

        class Box {
            fun cursor(): IntCursor = object : IntCursor {
                lateinit var value: String = "ready"
                override fun hasNext(): Boolean = true
            }
        }
        """

        _ = try semaContext(
            from: source,
            expecting: [.error("KSWIFTK-SEMA-LATEINIT", containing: "must not have an initializer")],
            includeStdlib: false
        )
    }

    @Test
    func testObjectLiteralTypedGetterReadsLaterLazyProperty() throws {
        let source = """
        package objectliteraltypedlazy

        interface HasValue {
            fun get(): String
        }

        class C {
            fun box(): HasValue = object : HasValue {
                val value: String get() = text
                val text by lazy { "OK" }
                override fun get(): String = value
            }
        }
        """

        _ = try semaContext(from: source, expecting: [], includeStdlib: true)
    }

    @Test
    func testObjectLiteralTypedGetterReadsLaterExtensionProperty() throws {
        let source = """
        package objectliteraltypedextension

        interface HasTag {
            fun get(): String
        }

        class C {
            fun box(): HasTag = object : HasTag {
                val value: String get() = "x".tag
                val String.tag get() = "OK"
                override fun get(): String = value
            }
        }
        """

        _ = try semaContext(from: source, expecting: [], includeStdlib: true)
    }

    @Test
    func testObjectLiteralNestedInnerClassReusesSymbolsAcrossRecheck() throws {
        let source = """
        package objectliteralnestedrecheck

        class Generic<T>(val t: T) {
            fun foo(): T {
                val o1 = object {
                    inner class InnerLocal1 {
                        val captured = t
                        fun bar(): T {
                            val o2 = object {
                                inner class InnerLocal2 {
                                    fun baz(): T = captured
                                }
                            }
                            return o2.InnerLocal2().baz()
                        }
                    }
                }
                return o1.InnerLocal1().bar()
            }
        }
        """

        let ctx = try semaContext(from: source, expecting: [], includeStdlib: true)
        let sema = try #require(ctx.sema)
        for name in ["InnerLocal1", "InnerLocal2"] {
            let id = ctx.interner.intern(name)
            let matches = Set(sema.bindings.declSymbols.values.filter {
                sema.symbols.symbol($0)?.name == id
            })
            #expect(matches.count == 1)
            let symbol = try #require(matches.first)
            #expect(sema.symbols.nominalLayout(for: symbol) != nil)
        }
    }
}

@Suite
struct LocalNominalGenericMemberMethodTypeParameterTests {
    private func memberFunctionSymbol(named name: String, in ctx: CompilationContext) throws -> SymbolID {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for expression in ast.arena.exprs {
            guard case let .objectLiteral(_, declID?, _) = expression,
                  case let .objectDecl(objectDecl)? = ast.arena.decl(declID)
            else {
                continue
            }
            for memberDeclID in objectDecl.memberFunctions {
                guard case let .funDecl(functionDecl)? = ast.arena.decl(memberDeclID),
                      ctx.interner.resolve(functionDecl.name) == name
                else {
                    continue
                }
                return try #require(sema.bindings.declSymbol(for: memberDeclID))
            }
        }
        return try #require(nil as SymbolID?, "Expected anonymous object member function '\(name)'")
    }

    @Test
    func resolvesAnonymousObjectGenericMemberMethods() throws {
        let ctx = try makeTestContext("""
        fun <T> test(): String {
            val x = object {
                fun <S> foo(value: S): S {
                    val copy: S = value
                    return copy
                }
                fun <S : CharSequence> anonymousBounded(value: S): S = value
                inline fun <reified S> matchesReified(value: Any): Boolean = value is S
            }
            return if (x.matchesReified<String>(x.anonymousBounded<String>(x.foo("OK")))) "OK" else "FAIL"
        }
        fun box() = test<Int>()
        """, fromSource: false)

        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let sema = try #require(ctx.sema)
        let bounded = try #require(sema.symbols.functionSignature(
            for: memberFunctionSymbol(named: "anonymousBounded", in: ctx)
        ))
        let boundedTypeParameter = try #require(bounded.typeParameterSymbols.first)
        #expect(sema.symbols.typeParameterUpperBounds(for: boundedTypeParameter).count == 1)

        let reified = try #require(sema.symbols.functionSignature(
            for: memberFunctionSymbol(named: "matchesReified", in: ctx)
        ))
        #expect(reified.reifiedTypeParameterIndices == Set([0]))
        let reifiedTypeParameter = try #require(reified.typeParameterSymbols.first)
        #expect(sema.symbols.symbol(reifiedTypeParameter)?.flags.contains(.reifiedTypeParameter) == true)
    }

    /// KUU-3867: members whose types are only inferred (`val stored = v`,
    /// `fun get() = stored`) may still resolve to a captured type parameter
    /// once the body refines them. The object keeps every lexical type
    /// parameter as its own type arguments so these members substitute
    /// through them exactly like a member spelling the parameter does.
    @Test
    func preservesInferredMembersBoundToCapturedTypeParameters() throws {
        let ctx = try makeTestContext("""
        private class Box {
            private fun <T : Any> make(v: T) = object {
                val stored = v
                fun get() = stored
            }
            fun use(): Int = make(6).get()
        }
        fun box(): Int = Box().use()
        """, fromSource: false)

        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    /// KUU-3867: a member spelling a captured parameter (`makeWindow(): List<T>`
    /// on a `object : It<R>` nested in `windowed<T, R>`) must keep the whole
    /// class prefix — the receiver-owner constraints bind it positionally to
    /// the object type's argument list — while members spelling none drop it.
    @Test
    func preservesNestedObjectsSpellingCapturedTypeParameters() throws {
        let ctx = try makeTestContext("""
        interface It<T> { fun hasNext(): Boolean; fun next(): T }
        interface Seq<T> { fun iterator(): It<T> }
        fun <T, R> Seq<T>.windowed(transform: (List<T>) -> R): Seq<R> {
            val source = this
            return object : Seq<R> {
                override fun iterator(): It<R> = object : It<R> {
                    val sourceIterator = source.iterator()
                    fun makeWindow(): List<T> = mutableListOf()
                    fun fill() {
                        while (sourceIterator.hasNext()) { }
                    }
                    fun compute() {
                        if (sourceIterator.hasNext()) { fill() }
                        transform(makeWindow())
                    }
                    override fun hasNext(): Boolean { compute(); return true }
                    override fun next(): R = transform(mutableListOf())
                }
            }
        }
        """, fromSource: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func resolvesLocalClassGenericMemberMethods() throws {
        let ctx = try makeTestContext("""
        fun box(): String {
            class Local {
                fun <S : CharSequence> identity(value: S): S {
                    val copy: S = value
                    return copy
                }
            }
            val local = Local()
            val inferred: String = local.identity("OK")
            return local.identity<String>(inferred)
        }
        """, fromSource: false)

        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func rejectsExplicitTypeArgumentOutsideLocalMethodBound() throws {
        let ctx = try makeTestContext("""
        fun invalid() {
            class Local {
                fun <S : CharSequence> bounded(value: S): S = value
            }
            Local().bounded<Int>(1)
        }
        """, fromSource: false)

        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(!errors.isEmpty, "An Int argument must not satisfy the CharSequence bound")
    }

    /// The shared stdlib cache covers artifact mode; `fromSource` exercises the bundled source path.
    private func makeTestContext(_ source: String, fromSource: Bool) throws -> CompilationContext {
        if fromSource {
            return makeContextFromSource(source, includeStdlib: true)
        }
        TestStdlibCache.shared.prepare()
        let library = try #require(
            CompilerOptions.defaultStdlibLibraryPath,
            "Shared stdlib artifact must be available"
        )
        let manifest = URL(fileURLWithPath: library).appendingPathComponent("manifest.json")
        try #require(FileManager.default.fileExists(atPath: manifest.path))
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

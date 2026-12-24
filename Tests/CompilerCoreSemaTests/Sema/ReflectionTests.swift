@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ReflectFindAnnotationTests {
    @Test func publicContractAndImportedCalls() throws {
        let ctx = try semaContext(from: [
            """
            package explicit
            import kotlin.reflect.KClass
            import kotlin.reflect.full.findAnnotation
            annotation class Tag(val value: String)
            class Host
            fun literal(): Tag? = Host::class.findAnnotation<Tag>()
            fun variable(k: KClass<*>): Tag? = k.findAnnotation<Tag>()
            fun inferred(k: KClass<*>): Tag? = k.findAnnotation()
            fun element(e: kotlin.reflect.KAnnotatedElement): Tag? = e.findAnnotation<Tag>()
            """,
            """
            package aliased
            import kotlin.reflect.full.findAnnotation as lookup
            annotation class Tag
            class Host
            fun literal(): Tag? = Host::class.lookup<Tag>()
            fun element(e: kotlin.reflect.KAnnotatedElement): Tag? = e.lookup<Tag>()
            """,
            """
            package wildcard
            import kotlin.reflect.full.*
            annotation class Tag
            class Host
            fun literal(): Tag? = Host::class.findAnnotation<Tag>()
            """,
        ], includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "full", "findAnnotation"].map(ctx.interner.intern)
        let chosen = try #require(sema.symbols.lookup(fqName: fqName))
        let symbol = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(symbol.visibility == .public)
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
        #expect(symbol.flags.contains(.inlineFunction))
        #expect(signature.reifiedTypeParameterIndices == [0])
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.typeParameterSymbols.count == 1)
        let receiver = try #require(signature.receiverType)
        guard case let .classType(receiverClass) = sema.types.kind(of: receiver),
              case let .typeParam(resultParameter) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected a KAnnotatedElement receiver and nullable type-parameter result")
            return
        }
        let receiverName = sema.symbols.symbol(receiverClass.classSymbol)?.fqName.map(ctx.interner.resolve)
        #expect(receiverName == ["kotlin", "reflect", "KAnnotatedElement"])
        #expect(resultParameter.symbol == signature.typeParameterSymbols.first)
        #expect(resultParameter.nullability == .nullable)
        let bounds = signature.typeParameterUpperBoundsList.flatMap { $0 }
        #expect(bounds.count == 1)
        let annotation = try #require(sema.symbols.lookup(fqName: ["kotlin", "Annotation"].map(ctx.interner.intern)))
        if case let .classType(bound) = sema.types.kind(of: try #require(bounds.first)) {
            #expect(bound.classSymbol == annotation)
            #expect(bound.nullability == .nonNull)
        } else { Issue.record("Expected the Annotation upper bound") }
        let bindings = sema.bindings.callBindings.filter { $0.value.chosenCallee == chosen }
        #expect(bindings.count == 7)
        for (expr, binding) in bindings {
            let searchType = sema.bindings.findAnnotationSearchType(for: expr)
            #expect(searchType == binding.substitutedTypeArguments.first)
            let resultType = try #require(sema.bindings.exprType(for: expr))
            #expect(sema.types.nullability(of: resultType) == .nullable)
            if case let .classType(result) = sema.types.kind(of: resultType) {
                let name = sema.symbols.symbol(result.classSymbol)?.name
                #expect(name == ctx.interner.intern("Tag"))
            } else { Issue.record("Expected a nullable Tag result") }
        }
    }

    @Test func invalidCallsAreRejected() throws {
        let sources = [
            "class Host; fun wrong() = Host::class.findAnnotation<Annotation>()",
            "import kotlin.reflect.full.findAnnotation as lookup\nclass Host; fun wrong() = Host::class.findAnnotation<Annotation>()",
            "import kotlin.reflect.full.findAnnotation\nclass Host; fun wrong() = Host::class.findAnnotation<Int>()",
            "import kotlin.reflect.full.findAnnotation\nclass Host; fun wrong() = Host::class.findAnnotation<Annotation>(1)",
            "import kotlin.reflect.full.findAnnotation\nfun wrong() = 1.findAnnotation<Annotation>()",
            "import kotlin.reflect.full.missingAnnotation\nfun main() {}",
            "class Host; fun wrong() = kotlin.reflect.full.findAnnotation<Annotation>(Host::class)",
        ]
        let ctx = makeContextFromSources(sources.enumerated().map { index, source in
            "package rejected\(index)\n" + source
        }, includeStdlib: true, allowDefaultStdlibLibrary: false)
        do { try runSema(ctx) } catch { }
        let errors = ctx.errorDiagnostics
        let files = ctx.sourceManager.fileIDs().filter { ctx.sourceManager.origin(of: $0) == .user }
        #expect(files.count == sources.count)
        for (index, file) in files.enumerated() {
            #expect(errors.contains { $0.primaryRange?.start.file == file },
                    "Expected a user-source diagnostic for: \(sources[index]); got \(errors)")
        }
    }

    @Test func userExtensionKeepsItsBody() throws {
        let ctx = try kirContext(from: """
        import kotlin.reflect.KClass
        fun <T> KClass<*>.findAnnotation(): Int = 7
        class Host
        fun main() { println(Host::class.findAnnotation<String>()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let body = try findKIRFunctionBody(named: "main", in: #require(ctx.kir), interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("findAnnotation"))
        #expect(!callees.contains("__kk_kclass_find_annotation_typed"))
    }
}

/// KSP-1324: `kotlin.reflect.findAssociatedObject` is a bundled Kotlin
/// source declaration (`Stdlib/kotlin/reflect/AssociatedObjects.kt`); the
/// compiler expands supported call sites to `__kk_kclass_find_associated_object`
/// via CallLowerer+KClassReflectMemberCalls.swift, so the decl carries no
/// external link name (mirroring the enumValues intrinsic). The synthetic stub
/// registered by `registerSyntheticPropertyInterfaceStubs` remains only as a
/// fallback for compilations without the stdlib.
@Suite
struct ReflectFindAssociatedObjectTests {
    @Test func userExtensionHasPriorityOverTheAssociatedObjectIntrinsic() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KClass
        inline fun <reified T> KClass<*>.findAssociatedObject(): String = "user"
        fun typed(k: KClass<*>): String = k.findAssociatedObject<String>()
        fun literal(): String = Int::class.findAssociatedObject<String>()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["sample", "findAssociatedObject"].map(ctx.interner.intern)
        let matches = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
        }
        #expect(matches.count == 2)
    }

    @Test func associatedObjectLookupValidatesTheAnnotationBoundAndArgumentCount() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.reflect.ExperimentalAssociatedObjects::class)
        import kotlin.reflect.KClass
        import kotlin.reflect.findAssociatedObject
        fun wrongBound(k: KClass<*>): Any? = k.findAssociatedObject<String>()
        fun extraArgument(k: KClass<*>): Any? = k.findAssociatedObject<Annotation>(42)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-BOUND" })
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    @Test func testFindAssociatedObject() throws {
        let sources = [
            """
            package sample0

            annotation class Smoke
            """,
            """
            package sample1

            import kotlin.reflect.KClass
            import kotlin.reflect.findAssociatedObject

            annotation class Binding

            fun find(kclass: KClass<*>): Any? = kclass.findAssociatedObject<Binding>()
            """,
            """
            package sample2

            import kotlin.reflect.ExperimentalAssociatedObjects
            import kotlin.reflect.KClass
            import kotlin.reflect.findAssociatedObject

            annotation class Binding

            @OptIn(ExperimentalAssociatedObjects::class)
            fun find(kclass: KClass<*>): Any? = kclass.findAssociatedObject<Binding>()
            """,
        ]

        let ctx = makeContextFromSources(sources, includeStdlib: true)
        do {
            try runSema(ctx)
        } catch {
            // Error diagnostics are asserted by each test.
        }

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "findAssociatedObject"].map { ctx.interner.intern($0) }
        #expect(
            sema.symbols.lookupAll(fqName: fqName).count == 1,
            Comment(rawValue: "Expected exactly one findAssociatedObject symbol, got: \(sema.symbols.lookupAll(fqName: fqName))")
        )
        let symbolID = try #require(sema.symbols.lookupAll(fqName: fqName).first)
        let symbol = try #require(sema.symbols.symbol(symbolID))
        let signature = try #require(sema.symbols.functionSignature(for: symbolID))

        #expect(symbol.kind == .function)
        #expect(symbol.visibility == .public)
        #expect(sema.symbols.isSourceBackedSymbol(symbolID))
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.flags.contains(.inlineFunction))
        #expect(sema.symbols.externalLinkName(for: symbolID) == nil)
        #expect(signature.parameterTypes.count == 0)
        #expect(signature.typeParameterSymbols.count == 1)
        #expect(signature.reifiedTypeParameterIndices == [0])
        #expect(sema.types.renderType(signature.returnType) == "Any?")

        guard let receiverType = signature.receiverType else {
            Issue.record("findAssociatedObject must be a KClass extension function")
            return
        }
        if case .classType(let classType) = sema.types.kind(of: receiverType),
           sema.symbols.symbol(classType.classSymbol)?.fqName == ["kotlin", "reflect", "KClass"].map({ ctx.interner.intern($0) }) {
            // Expected receiver shape.
        } else {
            Issue.record(Comment(rawValue: "Expected KClass receiver, got \(sema.types.renderType(receiverType))"))
        }

        let annotations = sema.symbols.annotations(for: symbolID)
        #expect(
            annotations.contains { $0.annotationFQName.hasSuffix("ExperimentalAssociatedObjects") },
            Comment(rawValue: "Expected findAssociatedObject to require ExperimentalAssociatedObjects opt-in, got: \(annotations)")
        )

        let paths = ctx.sourceManager.fileIDs().filter { ctx.sourceManager.origin(of: $0) == .user }
        #expect(paths.count == 3)

        let optInDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        let sample1Path = paths[1]
        let sample1OptInDiagnostics = optInDiagnostics.filter { $0.primaryRange?.start.file == sample1Path }
        let sample2Path = paths[2]
        let sample2OptInDiagnostics = optInDiagnostics.filter { $0.primaryRange?.start.file == sample2Path }

        #expect(sample1OptInDiagnostics.count == 1, Comment(rawValue: "Expected findAssociatedObject usage to require opt-in, got: \(ctx.diagnostics.diagnostics)"))
        #expect(sample2OptInDiagnostics.isEmpty, Comment(rawValue: "Expected @OptIn to satisfy findAssociatedObject usage, got: \(ctx.diagnostics.diagnostics)"))
    }

    @Test func testFindAssociatedObjectSyntheticFallbackWithoutStdlib() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let path = tempDir.appendingPathComponent("input0.kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(
            path: path,
            contents: Data("""
            package sample0

            annotation class Smoke
            """.utf8)
        )
        do {
            try runSema(ctx)
        } catch {
            // Error diagnostics are asserted by each test.
        }

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "findAssociatedObject"].map { ctx.interner.intern($0) }
        let symbolID = try #require(sema.symbols.lookupAll(fqName: fqName).first)
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.kind == .function)
        #expect(symbol.flags.contains(.synthetic))
    }
}

/// KUU-4070: `kotlin.reflect.full` is not a Kotlin default import — its
/// extensions must not resolve on member-style calls without an explicit
/// import. The `kotlin.reflect` shim surface (KSP-496) stays importless by
/// design; only the kotlin-reflect port package is gated.
@Suite
struct ReflectFullImportGatingTests {
    @Test func membersRequireReflectFullImport() throws {
        let sources = [
            // Each file uses one kotlin.reflect.full member without an
            // import; kotlinc reports an unresolved reference for all of
            // them.
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.isSubclassOf(String::class)",
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.isSuperclassOf(String::class)",
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.primaryConstructor",
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.starProjectedType",
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.createType()",
            "import kotlin.reflect.KClass\nfun f(k: KClass<*>) = k.findAnnotation<Annotation>()",
            // An aliased import exposes only the alias — the original name
            // stays unresolved.
            "import kotlin.reflect.KClass\nimport kotlin.reflect.full.isSubclassOf as checkSubclass\nfun f(k: KClass<*>) = k.isSubclassOf(String::class)",
        ]
        let ctx = makeContextFromSources(sources.enumerated().map { index, source in
            "package gated\(index)\n" + source
        }, includeStdlib: true, allowDefaultStdlibLibrary: false)
        do { try runSema(ctx) } catch { }
        let errors = ctx.errorDiagnostics
        let files = ctx.sourceManager.fileIDs().filter { ctx.sourceManager.origin(of: $0) == .user }
        #expect(files.count == sources.count)
        for (index, file) in files.enumerated() {
            #expect(
                errors.contains { $0.primaryRange?.start.file == file },
                "Expected a user-source diagnostic for: \(sources[index]); got \(errors)"
            )
        }
    }

    @Test func importedMembersResolve() throws {
        let ctx = try semaContext(from: [
            """
            package wildcard
            import kotlin.reflect.KClass
            import kotlin.reflect.full.*
            fun sub(k: KClass<*>) = k.isSubclassOf(String::class)
            fun sup(k: KClass<*>) = k.isSuperclassOf(String::class)
            fun ctor(k: KClass<*>) = k.primaryConstructor
            fun star(k: KClass<*>) = k.starProjectedType
            fun make(k: KClass<*>) = k.createType()
            """,
            """
            package exact
            import kotlin.reflect.KClass
            import kotlin.reflect.full.isSubclassOf
            fun sub(k: KClass<*>) = k.isSubclassOf(String::class)
            """,
            """
            package aliased
            import kotlin.reflect.KClass
            import kotlin.reflect.full.isSubclassOf as checkSubclass
            fun sub(k: KClass<*>) = k.checkSubclass(String::class)
            """,
        ], includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let reflectFullIsSubclassOf = Set(sema.symbols.lookupAll(fqName: [
            "kotlin", "reflect", "full", "isSubclassOf",
        ].map(ctx.interner.intern)))
        #expect(
            sema.bindings.callBindings.values.contains {
                reflectFullIsSubclassOf.contains($0.chosenCallee)
            },
            "Expected an imported call to bind kotlin.reflect.full.isSubclassOf"
        )
    }

    @Test func reflectShimMembersStayImportless() throws {
        // KSP-496: `kotlin.reflect` shim members are deliberately
        // member-like and remain callable without an import. Once the
        // reflect.full port is gated, an unqualified `cast`/`safeCast`
        // resolves unambiguously to the shim instead of reporting the
        // duplicate-candidate ambiguity from KUU-4070.
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun castValue(k: KClass<String>, v: Any?): String = k.cast(v)
        fun safeCastValue(k: KClass<String>, v: Any?): String? = k.safeCast(v)
        fun members(k: KClass<*>) = k.memberProperties
        fun declMembers(k: KClass<*>) = k.declaredMemberFunctions
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        for name in ["cast", "safeCast"] {
            let shimSymbols = Set(sema.symbols.lookupAll(fqName: [
                "kotlin", "reflect", name,
            ].map(ctx.interner.intern)))
            #expect(
                sema.bindings.callBindings.values.contains {
                    shimSymbols.contains($0.chosenCallee)
                },
                "Expected `\(name)` to bind the kotlin.reflect shim without an import"
            )
        }
    }
}

@Suite
struct ReflectKCallableSourceTests {
    private static let fixture = SemaFixture(surface: "KCallable", includeStdlib: true)

    @Test func bundledContractHasSourceBackedMembers() throws {
        let (sema, interner) = try Self.fixture.make(source: "fun noop() {}")
        let owner = ["kotlin", "reflect", "KCallable"].map(interner.intern)
        for name in ["call", "callBy", "parameters", "typeParameters", "visibility", "isFinal", "isOpen", "isAbstract", "isSuspend", "annotations"] {
            let member = try #require(sema.symbols.lookup(fqName: owner + [interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
        }
        let callable = try #require(sema.symbols.lookup(fqName: owner))
        let layout = try #require(sema.symbols.nominalLayout(for: callable))
        #expect(layout.vtableSize == 2)
    }

    @Test func referencesResolveInheritedCallableContract() throws {
        _ = try Self.fixture.make(source: """
        import kotlin.reflect.KCallable
        class C(var v: Int) { fun f(x: Int) = x * 2 }
        fun top(a: Int = 4) = a + 1
        fun check() {
            val function = ::top
            val callable: KCallable<Int> = ::top
            val erasedResult: Int = callable.call(1)
            val result: Int = function.call(1)
            val parameters = function.parameters
            val defaultResult: Int = function.callBy(emptyMap())
            val isFinal: Boolean = function.isFinal
            val memberResult: Int = C::f.call(C(3), 21)
            val constant: Boolean = C::v.isConst
            val late: Boolean = C::v.isLateinit
            val getterResult: Int = C::v.getter.call(C(3))
            C::v.setter.call(C(3), 9)
            val directGetter: Int = C::v.getter(C(3))
            C::v.setter(C(3), 10)
        }
        """)
    }

    /// KUU-4088: a callable reference satisfies `F : KCallable<R>` /
    /// `F : KFunction<R>` bounds — the reference's return type binds R.
    /// Property references qualify too; this is the assertk `having` shape.
    @Test func callableReferenceSatisfiesKCallableTypeParameterBound() throws {
        _ = try Self.fixture.make(source: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        class Person(val name: String, val age: Int)
        fun <R, F> useK(c: F): String where F : KCallable<R> = c.name
        fun <R, F> useKFn(c: F): String where F : KFunction<R> = c.name
        fun <F> useKStar(c: F): String where F : KCallable<*> = c.name
        fun <R> take(c: KCallable<R>): String = c.name
        fun <T, R, F> having(subject: T, callable: F): String where F : (T) -> R, F : KCallable<R> = callable.name
        fun inc(x: Int) = x + 1
        fun greet(p: Person) = "hi"
        fun check() {
            useK(::inc)
            useKFn(::inc)
            useKStar(::inc)
            take(::inc)
            useK(Person::name)
            val p = Person("a", 1)
            having(p, Person::name)
            having(p, Person::age)
            having(p, ::greet)
        }
        """)
    }

    /// KUU-4088 parity: a plain lambda still cannot satisfy `F : KCallable<R>`
    /// — lambdas carry no reflective contract, so kotlinc rejects them too.
    @Test func lambdaDoesNotSatisfyKCallableTypeParameterBound() throws {
        let ctx = try semaContext(
            from: ["""
        import kotlin.reflect.KCallable
        fun <R, F> useK(c: F): String where F : KCallable<R> = c.name
        fun check() { useK { x: Int -> x + 1 } }
        """],
            expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)],
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.contains { $0.code == "KSWIFTK-TYPE-0001" },
            "Expected KSWIFTK-TYPE-0001 for a lambda against a KCallable bound, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}

/// STDLIB-REFLECT-067: Sema inference for KClass kind/modifier boolean members
/// (`isData` / `isSealed` / `isValue`) on both a class-literal receiver and a
/// stored `KClass<T>` variable receiver.
@Suite(.serialized)
struct ReflectKClassBooleanIntrospectionTests {
    private static let sharedSource = """
    import kotlin.reflect.KClass

    data class Point(val x: Int)

    fun isDataOf(): Boolean = Point::class.isData
    fun isSealedOf(): Boolean = Point::class.isSealed
    fun isValueOf(): Boolean = Point::class.isValue

    fun variableIsDataOf(k: KClass<Point>): Boolean = k.isData
    fun variableIsSealedOf(k: KClass<Point>): Boolean = k.isSealed
    fun variableIsValueOf(k: KClass<Point>): Boolean = k.isValue
    """

    private static nonisolated(unsafe) var _sharedSema: (SemaModule, StringInterner, CompilationContext)?

    private func sharedSema() throws -> (SemaModule, StringInterner, CompilationContext) {
        if let cached = Self._sharedSema { return cached }
        var result: (SemaModule, StringInterner, CompilationContext)?
        try withTemporaryFile(contents: Self.sharedSource) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(
                !(ctx.diagnostics.hasError),
                Comment(rawValue: "Expected KClass boolean introspection source to type-check, got: \(ctx.diagnostics.diagnostics)")
            )
            result = (try #require(ctx.sema), ctx.interner, ctx)
        }
        let triple = try #require(result)
        Self._sharedSema = triple
        return triple
    }

    @Test func testClassLiteralBooleanMembersInferBoolean() throws {
        let (sema, interner, _) = try sharedSema()
        for functionName in ["isDataOf", "isSealedOf", "isValueOf"] {
            let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern(functionName)]))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(
                signature.returnType == sema.types.booleanType,
                Comment(rawValue: "\(functionName) should infer Boolean from a KClass boolean member")
            )
        }
    }

    @Test func testVariableReceiverBooleanMembersInferBoolean() throws {
        let (sema, interner, _) = try sharedSema()
        for functionName in ["variableIsDataOf", "variableIsSealedOf", "variableIsValueOf"] {
            let symbol = try #require(sema.symbols.lookup(fqName: [interner.intern(functionName)]))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(
                signature.returnType == sema.types.booleanType,
                Comment(rawValue: "\(functionName) should infer Boolean from a KClass<T> variable boolean member")
            )
        }
    }
}

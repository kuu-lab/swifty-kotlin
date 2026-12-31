@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct ReifiedCallableReferenceTests {
    @Test
    func erasedTypeParametersCannotSupplyReifiedCallArguments() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.typeOf
        import kotlin.reflect.typeOf as reflected
        inline fun <reified T> token(): Boolean = true
        inline fun <reified T> inferredToken(value: T): Boolean = true
        inline fun <reified T> Any.extensionToken(): Boolean = true
        class Holder { inline fun <reified T> memberToken(): Boolean = true }

        fun <T> bare() = token<T>()
        fun <T> member(value: Holder) = value.memberToken<T>()
        fun <T> extensionCall(value: Any) = value.extensionToken<T>()
        fun <T> qualified() = kotlin.reflect.typeOf<T>()
        fun <T> aliased() = reflected<T>()
        fun <T : CharSequence> nullableErased() = typeOf<T?>()
        fun <T> inferredErased(value: T) = inferredToken(value)
        fun <T : CharSequence> inferredBounded(value: T) = inferredToken(value)

        inline fun <reified T : CharSequence> forwarded() = token<T?>()
        fun concrete() = token<String>()
        fun <T> nested() = typeOf<List<T>>()
        fun <T> ordinary(value: T): T = value
        fun <T> inferred(value: T): T = ordinary(value)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-REIFIED", count: 8))
        #expect(ctx.errorDiagnostics.allSatisfy {
            $0.message.contains("Cannot use 'T' as reified type parameter.")
        })
    }

    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    @Test
    func primitiveContextInfersReifiedCallableReferenceInputs() throws {
        let context = try frontend(["""
        inline fun <reified T> name(value: T): String = "name"
        inline fun <reified A, reified B> pair(first: A, second: B): String = "pair"
        fun anyName(value: Any): String = "any"
        val primitive: (Int) -> String = ::name
        val reference: (String) -> String = ::name
        val mixed: (String, Int) -> String = ::pair
        val erased: (Int) -> String = ::anyName
        """], fromSource: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context), case .callableRef = expression,
                  sema.bindings.callableReferenceBinding(for: id) != nil else { return nil }
            return id
        }
        let bindings = references.compactMap { sema.bindings.callableReferenceBinding(for: $0) }
        #expect(bindings.contains { $0.substitutedTypeArguments == [sema.types.intType] && $0.isCallableReferenceAdapter })
        #expect(bindings.contains { $0.substitutedTypeArguments.count == 2 && $0.substitutedTypeArguments[1] == sema.types.intType && $0.isCallableReferenceAdapter })
        #expect(bindings.contains { $0.substitutedTypeArguments.isEmpty && $0.isCallableReferenceAdapter })
    }

    @Test
    func referencesStoreDeclarationOrderTypeArgumentsAndOuterTokens() throws {
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_reference_reified_tokens.kt"), encoding: .utf8)
        let context = try frontend([source], fromSource: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context), case .callableRef = expression,
                  let target = sema.bindings.identifierSymbol(for: id),
                  sema.symbols.functionSignature(for: target)?.reifiedTypeParameterIndices.isEmpty == false
            else { return nil }
            return id
        }
        #expect(references.count >= 15)
        for reference in references {
            let binding = try #require(sema.bindings.callableReferenceBinding(for: reference))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == signature.typeParameterSymbols.count)
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues:
                signature.parameterTypes.indices.map { ($0, $0) }
            ))
            #expect(sema.bindings.callBinding(for: reference) == nil)
            for index in signature.reifiedTypeParameterIndices {
                let argument = binding.substitutedTypeArguments[index]
                #expect(argument != sema.types.errorType)
                if case let .typeParam(parameter) = sema.types.kind(of: argument) {
                    #expect(sema.symbols.symbol(parameter.symbol)?.flags.contains(.reifiedTypeParameter) == true)
                }
            }
        }
        let outerCaptures = sema.symbols.allSymbols().flatMap { owner in
            sema.bindings.objectLiteralCaptureSymbols(for: owner.id)
        }.filter { sema.symbols.symbol($0)?.flags.contains(.reifiedTypeParameter) == true }
        #expect(outerCaptures.count >= 2)
        #expect(outerCaptures.allSatisfy { sema.bindings.capturedLocalType(for: $0) == sema.types.intType })
    }

    @Test
    func contextualInputEvidenceInfersOnlyTheCallersReturnLeaf() throws {
        let context = try frontend(["""
        inline fun <reified T> name(value: T): String = T::class.simpleName ?: "unknown"
        inline fun <reified T> both(first: T, second: T): String = name(first)
        fun <R> apply(value: Int, reference: (Int) -> R): R = reference(value)
        fun <R> use(value: R, reference: (Int, R) -> String): String = reference(1, value)
        val applied: String = apply(1, ::name)
        class Other
        val correlated: String = use(Other(), ::both)
        val mapped: List<String> = listOf("x", "y").map(::name)
        inline fun <reified T> factory(): () -> ((T) -> String) = { ::name }
        fun pick(value: Int): Int = value
        inline fun <reified T> pick(value: T): String = name(value)
        fun <R : Number> boundedResult(reference: (Int) -> R): R = reference(1)
        val selected: Int = boundedResult(::pick)
        class Shadow<T> { inline fun <reified T> reference(): (T) -> String = ::name }
        val shadowed: (String) -> String = Shadow<Int>().reference<String>()
        inline fun <reified T> maybe(value: T): String? = null
        fun <R : Any> nullableResult(reference: (Int) -> R?): R? = reference(1)
        val nullable: String? = nullableResult(::maybe)
        inline fun <reified T> make(): T = TODO()
        fun <R> result(reference: () -> R): R = reference()
        val made: String = result(::make)
        interface Parent
        interface Child : Parent
        class Impl : Child
        fun <R : Child> boundedReference(reference: () -> R): R = reference()
        val boundedLambda: Parent = boundedReference { Impl() }
        val boundedCallable: Parent = boundedReference(::make)
        """], fromSource: false)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let references = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: context), case let .callableRef(_, member, _) = expression else { return nil }
            // T::class is a class literal; it does not invoke a function or
            // need the callable-reference argument binding under test.
            return context.interner.resolve(member) == "class" ? nil : id
        }
        // Lambda parsing retains provisional nodes in the arena. Check the
        // typed nodes while requiring coverage of every source occurrence.
        let typedReferences = references.filter { sema.bindings.exprType(for: $0) != nil }
        let ranges = Set(references.compactMap { ast.arena.exprRange($0) })
        #expect(ranges == Set(typedReferences.compactMap { ast.arena.exprRange($0) }))
        #expect(ranges.count == 9)
        for id in typedReferences {
            guard case let .callableRef(_, member, _) = ast.arena.expr(id) else { continue }
            #expect(sema.bindings.callableRefKind(for: id) == .functionRef)
            if context.interner.resolve(member) == "pick" {
                let target = try #require(sema.bindings.identifierSymbol(for: id))
                let signature = try #require(sema.symbols.functionSignature(for: target))
                #expect(signature.typeParameterSymbols.isEmpty)
                #expect(signature.returnType == sema.types.intType)
            } else {
                let binding = try #require(sema.bindings.callableReferenceBinding(for: id))
                if let type = sema.bindings.exprType(for: id), case let .functionType(function) = sema.types.kind(of: type),
                   let parameter = function.params.first, case let .typeParam(rigid) = sema.types.kind(of: parameter) {
                    #expect(binding.substitutedTypeArguments.contains(parameter))
                    #expect(sema.symbols.symbol(rigid.symbol)?.flags.contains(.reifiedTypeParameter) == true)
                }
            }
        }
    }

    @Test
    func invalidReifiedArgumentsAndKnownShapesAreRejected() throws {
        let probes: [(String, String)] = [
            ("fun <U> bad(): (U) -> String = ::name", "KSWIFTK-SEMA-REIFIED"),
            ("val bad: (String) -> String = ::bounded", "KSWIFTK-SEMA-INFER"),
            ("val bad = ::name", "KSWIFTK-SEMA-INFER"),
            ("val bad: (Int, Int) -> String = ::name", "KSWIFTK-SEMA-INFER"),
            ("val bad: (String) -> String = ::suspended", "KSWIFTK-SEMA-INFER"),
            ("val bad: (String?) -> String = ::nonNull", "KSWIFTK-SEMA-INFER"),
            ("val bad: (String) -> Int = ::name", "KSWIFTK-SEMA-INFER"),
            ("fun <R> use(f: (Int, Int) -> R): R = f(1, 2); val bad = use(::name)", "KSWIFTK-SEMA-INFER"),
            ("fun <R> use(f: (Int) -> List<R>): List<R> = f(1); val bad = use(::name)", "KSWIFTK-SEMA-INFER"),
            ("fun <R> use(f: (Int) -> R): R = f(1); val bad = use(::suspended)", "KSWIFTK-SEMA-INFER"),
        ]
        let context = try frontend(probes.enumerated().map { index, probe in
            """
            package reifiednegative\(index)
            inline fun <reified T> name(value: T): String = T::class.simpleName ?: "unknown"
            inline fun <reified T : Number> bounded(value: T): String = name(value)
            inline fun <reified T : Any> nonNull(value: T): String = name(value)
            suspend inline fun <reified T> suspended(value: T): String = name(value)
            \(probe.0)
            """
        }, fromSource: false)
        for (index, probe) in probes.enumerated() {
            let file = try #require(context.sourceManager.fileID(forPath: "/tmp/reified-callable-reference-\(index).kt"))
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == probe.1 && $0.primaryRange?.start.file == file
            }, "\(probe.0): \(context.diagnostics.diagnostics)")
        }
    }

    @Test
    func reifiedClassLiteralCanDispatchMembersWithoutWeakeningOtherBounds() throws {
        let valid = """
        inline fun <reified T> same() = T::class == String::class
        inline fun <reified T> matches(value: Any) = T::class.isInstance(value)
        inline fun <reified T> cached(): Boolean { val k = T::class; return k.equals(String::class) }
        fun nullable() = same<String?>()
        """
        let rejected = [
            "inline fun <reified T> explicitResult(): KClass<T> = T::class",
            "fun <R : Any> take(k: KClass<R>) {}; inline fun <reified T> argument() = take(T::class)",
            "fun <R : Any> KClass<R>.ext() = true; inline fun <reified T> extensionCall() = T::class.ext()",
        ]
        let sources = ([valid] + rejected).enumerated().map { index, probe in
            """
            package classliteral\(index)
            import kotlin.reflect.KClass
            \(probe)
            """
        }
        let context = try frontend(sources, fromSource: false)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == rejected.count, "\(errors)")
        for index in rejected.indices {
            let file = try #require(context.sourceManager.fileID(forPath: "/tmp/reified-callable-reference-\(index + 1).kt"))
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-BOUND" && $0.primaryRange?.start.file == file })
        }
    }

    private func frontend(_ sources: [String], fromSource: Bool) throws -> CompilationContext {
        let paths = sources.indices.map { "/tmp/reified-callable-reference-\($0).kt" }
        let stdlib: String?
        if fromSource {
            stdlib = nil
        } else {
            TestStdlibCache.shared.prepare()
            stdlib = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "ReifiedCallableReference", inputs: paths, outputPath: "/tmp/reified-callable-reference", emit: .kirDump,
            target: defaultTargetTriple(), stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: Dictionary(uniqueKeysWithValues: zip(paths, sources.map { Data($0.utf8) }))).context
    }
}

@Suite
struct ReifiedEnumValuesTests {
    @Test
    func acceptsReifiedSelfBoundAndPreservesElementType() throws {
        let ctx = makeContextFromSource("""
        enum class E { A, B }
        inline fun <reified T : Enum<T>> values(): List<T> = enumValues<T>().toList()
        inline fun <reified T> whereValues(): Array<T> where T : Enum<T> = enumValues<T>()
        """, includeStdlib: true)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = sema.bindings.callBindings.filter {
            isUserSourceExpr($0.key, in: ctx)
                && sema.bindings.stdlibSpecialCallKind(for: $0.key) == .enumValues
                && $0.value.substitutedTypeArguments.contains { type in
                    if case .typeParam = sema.types.kind(of: type) { return true }
                    return false
                }
        }
        #expect(calls.count == 2)
        for (expr, binding) in calls {
            let result = try #require(sema.bindings.exprTypes[expr])
            guard case let .classType(array) = sema.types.kind(of: result) else {
                Issue.record("Expected Array<T>")
                continue
            }
            #expect(array.args == [.invariant(binding.substitutedTypeArguments[0])])
        }
    }

    @Test(arguments: [
        "fun <T : Enum<T>> bad() = enumValues<T>()",
        "inline fun <reified T> bad() = enumValues<T>()",
        "inline fun <reified T : Enum<T>> bad() = enumValues<T?>()",
        "fun bad() = enumValues<String>()",
    ])
    func rejectsInvalidTypeArguments(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002" && $0.message.contains("non-nullable enum")
        })
    }
}

@Suite
struct ReifiedTypeArgumentInferenceTests {
    @Test
    func definitelyNonNullTypeParameterCanBeForwardedToReifiedReceiver() throws {
        let source = """
        class Box<T> { constructor() }
        inline fun <reified T> T.wrap(): Box<T> = Box<T>()
        inline fun <reified U> typed(value: U & Any): Box<*> = value.wrap()
        fun <U> erased(value: U & Any): Box<*> = value.wrap()
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test
    func nativeArrayOfAcceptsDefinitelyNonNullTypeParameter() throws {
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        inline fun <reified U> typed(value: U & Any): Array<*> = arrayOf(value)
        fun <U> erased(value: U & Any): Array<*> = arrayOf(value)
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test
    func nativeArrayOfIntrinsicRejectsInferredIntersection() throws {
        let source = """
        package kotlin

        interface Marker
        interface Render
        class First : Marker, Render
        class Second : Marker, Render
        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun arrayOfCall() = arrayOf(First(), Second())
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-REIFIED", "Expected a reified arrayOf diagnostic: \(errors)")
    }

    @Test
    func inferredIntersectionIsRejectedOnlyForReifiedArguments() throws {
        let source = """
        package reifiedintersection

        interface Marker
        interface Render
        class First : Marker, Render
        class Second : Marker, Render
        class Box<T> { constructor() }

        inline fun <reified T> arrayOf(vararg elements: T): Box<T> = Box<T>()
        fun reifiedCall() = arrayOf(First(), Second())

        fun <T> listOf(first: T, second: T): T = first
        fun nonReifiedCall() = listOf(First(), Second())
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "Unexpected diagnostics: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-REIFIED", "Expected a reified intersection diagnostic: \(errors)")

        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let nonReifiedCall = try #require(ast.arena.exprs.indices.compactMap { index -> CallBinding? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.path(of: range.start.file) == context.inputPath(),
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  context.interner.resolve(symbol.name) == "listOf"
            else {
                return nil
            }
            return binding
        }.first)
        #expect(nonReifiedCall.substitutedTypeArguments.count == 1)
        let inferred = try #require(nonReifiedCall.substitutedTypeArguments.first)
        #expect(isIntersection(inferred, in: sema))
    }

    @Test
    func nativeArrayOfRejectsInferredBuiltinIntersection() throws {
        // kotlinc rejects both calls under KT-72035: the mixed builtin join
        // shares Comparable + Serializable, which inference must keep as an
        // intersection instead of collapsing to bare `Comparable<*>`.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun stringAndInt() = arrayOf("a", 1)
        fun nullableStringAndInt() = arrayOf("a", null, 1)
        fun charAndInt() = arrayOf('a', 1)
        fun boolAndInt() = arrayOf(true, 1)
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 4, "Unexpected diagnostics: \(errors)")
        #expect(
            errors.allSatisfy { $0.code == "KSWIFTK-SEMA-REIFIED" },
            "Expected reified arrayOf diagnostics: \(errors)"
        )
    }

    @Test
    func nativeArrayOfRejectsMixedNumericJoin() throws {
        // `Int` + `Double` joins as `Number & Comparable<*>` on the JVM, not
        // bare `Number`, so reifying the join is still an intersection.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun intAndDouble() = arrayOf(1, 1.5)
        fun floatAndDouble() = arrayOf(1.5f, 2.0)
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 2, "Unexpected diagnostics: \(errors)")
        #expect(
            errors.allSatisfy { $0.code == "KSWIFTK-SEMA-REIFIED" },
            "Expected reified arrayOf diagnostics: \(errors)"
        )
    }

    @Test
    func nativeArrayOfAcceptsIntegerFamilyJoins() throws {
        // Integer literals adopt the widest member (`1` fits `Long` and the
        // unsigned types), so a pure integer-family join is not an
        // intersection on the JVM either.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun intAndLongLiteral() = arrayOf(1, 2L)
        fun longAndIntLiteral() = arrayOf(1L, 2)
        fun uIntAndULongLiteral() = arrayOf(1u, 2uL)
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test
    func nativeArrayOfRejectsDeclaredSignedIntegerJoins() throws {
        // KUU-4160: distinct *declared* signed integer types share only
        // `Number & Comparable<*>` on the JVM, so reifying their join is an
        // intersection even though a literal in the same slot would adopt.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun declaredJoins() {
            val b: Byte = 1
            val s: Short = 2
            val i: Int = 3
            val l: Long = 4L
            arrayOf(i, 2L)
            arrayOf(b, s)
            arrayOf(s, i)
            arrayOf(i, l)
            arrayOf(b, 200)
            arrayOf(i, 5000000000)
        }
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.count == 6, "Unexpected diagnostics: \(errors)")
        #expect(
            errors.allSatisfy { $0.code == "KSWIFTK-SEMA-REIFIED" },
            "Expected reified arrayOf diagnostics: \(errors)"
        )
    }

    @Test
    func nativeArrayOfAcceptsLiteralAndUnsignedIntegerJoins() throws {
        // KUU-4160: a literal bound adopts a declared member of its literal
        // type set, and any unsigned member unifies the join on a single
        // `Comparable<*>` bound — kotlinc accepts all of these.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun adoptableJoins() {
            val b: Byte = 1
            val i: Int = 3
            val l: Long = 4L
            val ub: UByte = 1u
            val u: UInt = 3u
            arrayOf(1, 2L)
            arrayOf(1, i)
            arrayOf(i, 1)
            arrayOf(1, l)
            arrayOf(b, 100)
            arrayOf(1, ub)
            arrayOf(ub, i)
            arrayOf(1, u)
            arrayOf(i, 2u)
            arrayOf(1u, i)
            arrayOf(1, 2uL)
            arrayOf(1u, 2uL)
        }
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    @Test
    func mixedSignednessLiteralJoinFailsInference() throws {
        // KUU-4160: `1` + `2u` share no literal-type member, so kotlinc
        // reports a plain type mismatch instead of an intersection — the
        // solve must fail for reified and non-reified parameters alike.
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun <T> pick(first: T, second: T): T = first
        fun mismatched() {
            arrayOf(1, 2u)
            arrayOf(2u, 1)
            pick(1, 2u)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(context)

            let errors = context.errorDiagnostics
            #expect(errors.count >= 3, "Unexpected diagnostics: \(errors)")
            #expect(
                errors.allSatisfy { $0.code != "KSWIFTK-SEMA-REIFIED" },
                "Expected inference failures, not reified diagnostics: \(errors)"
            )
        }
    }

    @Test
    func nonReifiedInferenceStillInfersMixedBuiltinJoin() throws {
        let source = """
        package builtinjoin

        fun <T> pick(first: T, second: T): T = first
        fun stringAndInt() = pick("a", 1)
        fun intAndDouble() = pick(1, 1.5)
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let pickBindings = ast.arena.exprs.indices.compactMap { index -> CallBinding? in
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  context.sourceManager.path(of: range.start.file) == context.inputPath(),
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  context.interner.resolve(symbol.name) == "pick"
            else {
                return nil
            }
            return binding
        }
        #expect(pickBindings.count == 2)
        for binding in pickBindings {
            let inferred = try #require(binding.substitutedTypeArguments.first)
            #expect(isIntersection(inferred, in: sema))
        }
    }

    @Test
    func explicitTypeArgumentKeepsMixedBuiltinJoinAccepted() throws {
        let source = """
        package kotlin

        fun <T> arrayOf(vararg elements: T): Array<T> = null!!
        fun explicit() = arrayOf<Any?>("a", null, 1)
        fun expectedTypeDirected(): Array<Any> = arrayOf("a", 1)
        """

        let context = try semaContext(from: source, includeStdlib: false)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
    }

    private func isIntersection(_ type: TypeID, in sema: SemaModule) -> Bool {
        if case .intersection = sema.types.kind(of: type) { return true }
        return false
    }
}

@Suite
struct ReifiedTypeParameterPlacementTests {
    private func check(_ source: String) throws -> CompilationContext {
        let input = "/virtual/reified-placement.kt"
        let context = makeCompilationContext(inputs: [input], includeStdlib: false)
        _ = context.sourceManager.addFile(path: input, contents: Data(source.utf8))
        try runSema(context)
        return context
    }

    @Test(arguments: [
        "class Generic<reified T>",
        "interface Iface<reified T> { fun f(): T }",
        "annotation class Ann<reified T>",
        "enum class E<reified T> { A }",
        "class Outer { class Nested<reified T> }",
        "interface Outer { class Nested<reified T> }",
        "fun main() { class Local<reified T> }",
        "typealias Alias<reified T> = (T) -> T",
        "class Outer { typealias Alias<reified T> = (T) -> T }",
        "fun <reified T> nonInline(value: T): T = value",
    ])
    func reifiedOutsideInlineFunctionIsRejected(source: String) throws {
        let context = try check(source)
        #expect(
            context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0020" },
            "\(source): \(context.diagnostics.diagnostics)"
        )
    }

    @Test(arguments: [
        "inline fun <reified T> id(value: T): T = value",
        "class Box<T>(var value: T)\ninline val <reified T> Box<T>.same: T get() = value",
        "class Plain<out T>(val value: T)",
        "interface Iface<in T> { fun accept(value: T) }",
        "typealias Alias<T> = (T) -> T",
    ])
    func validTypeParameterPlacementsAreAccepted(source: String) throws {
        let context = try check(source)
        #expect(!context.diagnostics.hasError, "\(source): \(context.diagnostics.diagnostics)")
    }
}

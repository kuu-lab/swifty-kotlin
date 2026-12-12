@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct StarImportNominalTypeResolutionTests {
    private let declarations = """
    package mycharset

    open class Charset {
        fun newEncoder(): Int = 7
    }

    object Charsets {
        val UTF_8: Charset = Charset()
    }
    """

    @Test
    func testStarImportedNominalTypeRetainsItsMembersAndDefaultValueIdentity() throws {
        let use = """
        package other
        import mycharset.*

        fun use(charset: Charset): Int = charset.newEncoder()
        fun encode(charset: Charset = Charsets.UTF_8): Int = charset.newEncoder()
        """
        let ctx = try semaContext(from: [declarations, use], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let charset = try #require(sema.symbols.lookup(
            fqName: ["mycharset", "Charset"].map { interner.intern($0) }
        ))
        let otherUse = try #require(sema.symbols.lookupAll(
            fqName: ["other", "use"].map { interner.intern($0) }
        ).first)
        let useSignature = try #require(sema.symbols.functionSignature(for: otherUse))
        guard case let .classType(parameter) = sema.types.kind(of: useSignature.parameterTypes[0]) else {
            Issue.record("Expected a nominal Charset parameter")
            return
        }
        #expect(parameter.classSymbol == charset)
    }

    @Test
    func testExplicitImportWinsAgainstCompetingStarImport() throws {
        let other = """
        package competing
        class Charset
        """
        let use = """
        package other
        import mycharset.*
        import competing.Charset

        fun choose(value: Charset): Charset = value
        """
        let ctx = try semaContext(from: [declarations, other, use], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let competing = try #require(sema.symbols.lookup(
            fqName: ["competing", "Charset"].map { interner.intern($0) }
        ))
        let choose = try #require(sema.symbols.lookupAll(
            fqName: ["other", "choose"].map { interner.intern($0) }
        ).first)
        let signature = try #require(sema.symbols.functionSignature(for: choose))
        guard case let .classType(parameter) = sema.types.kind(of: signature.parameterTypes[0]) else {
            Issue.record("Expected an explicitly imported Charset parameter")
            return
        }
        #expect(parameter.classSymbol == competing)
    }
}

/// KSP-651: declaration-site variance projection must not swallow star projections,
/// otherwise `List<*>` / `Sequence<*>` arguments leave the callee's type variables
/// unconstrained and inference fails.
@Suite
struct StarProjectionGenericInferenceTests {
    @Test
    func testStarProjectedFBoundedMemberRemainsCallable() throws {
        let ctx = try semaContext(from: """
        interface Copyable<T> where T : Throwable, T : Copyable<T> {
            fun copy(): T?
            fun <U : Number> checked(value: U): U
        }
        fun copy(value: Copyable<*>): Throwable? = value.copy()
        fun checked(value: Copyable<*>): Int = value.checked(7)
        """, includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
    }

    @Test
    func testStarProjectedReceiverStillChecksMethodTypeParameterBounds() throws {
        let ctx = try semaContext(from: """
        interface Copyable<T> where T : Throwable, T : Copyable<T> {
            fun <U : Number> checked(value: U): U
        }
        fun invalid(value: Copyable<*>) = value.checked<String>("wrong")
        """, expecting: [.anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
        })
    }

    @Test
    func testStarProjectedFBoundDoesNotAcceptAnUpperBoundAsInput() throws {
        for member in ["fun accept(value: T)", "fun <U : T> accept(value: U)"] {
            let ctx = try semaContext(from: """
            interface Copyable<T> where T : Throwable, T : Copyable<T> {
                \(member)
            }
            fun invalid(value: Copyable<*>) = value.accept(Exception())
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test
    func testStarProjectionArgumentConstrainsCalleeTypeVariable() throws {
        let source = """
        fun <T> firstOrDef(xs: List<T>): T? = xs.firstOrNull()

        fun <T> sizeOf(xs: Collection<T>): Int = xs.size

        fun <T> countSeq(s: Sequence<T>): Int = s.count()

        fun useStarList(xs: List<*>): String {
            val first = firstOrDef(xs)
            val size = sizeOf(xs)
            return "$first $size"
        }

        fun useStarSequence(s: Sequence<*>): Int = countSeq(s)
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)

            assertNoDiagnostic("KSWIFTK-SEMA-INFER", in: ctx)
            assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        }
    }
}

@Suite
struct StarArgumentDependentBoundTests {
    @Test
    func boundOnStarProjectedSiblingAcceptsStarProjectedArgument() throws {
        let ctx = try semaContext(from: """
        interface Ext<C : Any>
        interface Factory<C : Any, E : Ext<C>>

        fun <T : Ext<*>> pick(factory: Factory<*, T>): Factory<*, T> = factory
        fun widen(factory: Factory<*, Ext<*>>): Factory<*, Ext<*>> = factory
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func boundOnConcreteSiblingStillRejectsMismatchedArgument() throws {
        _ = try semaContext(
            from: """
            interface Ext<C : Any>
            interface Factory<C : Any, E : Ext<C>>

            fun mismatch(factory: Factory<String, Ext<Int>>) {}
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND")],
            includeStdlib: true
        )
    }
}

@Suite struct ProjectedInheritedReceiverWriteTests {
    @Test(arguments: [
        "fun check(values: List<Any>) { if (values is MutableList<*>) values.add(Any()) }",
        "fun check(values: MutableList<*>) { values.add(Any()) }",
        "fun check(values: MutableList<out Number>) { values.add(1) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<out Number>) { value.put(1) }",
        "interface Read<out T>; interface Sink<T> { fun put(value: T) }; fun check(value: Read<Any>) { if (value is Sink<*>) value.put(Any()) }",
    ])
    func invariantStarChecksDoNotPermitWiderWrites(source: String) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
    @Test(arguments: [
        "fun check(values: MutableList<Any>) { values.add(Any()) }",
        "fun check(values: MutableList<in String>) { values.add(\"one\") }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<in String>) { value.put(\"one\") }",
    ])
    func invariantAndContravariantReceiversKeepWritableValues(source: String) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }


    @Test(arguments: [
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop()) }",
        "interface Sink<T> { fun put(value: T) }; fun check(value: Sink<*>) { value.put(stop()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(second = stop(), first = stop()) }",
    ])
    func projectedInputsAcceptOnlyNonReturningArguments(source: String) throws {
        try check(source, accepted: true)
    }

    @Test(arguments: [
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(nullableStop()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop(), Any()) }",
        "interface Sink<T> { fun put(first: T, second: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(second = Any(), first = stop()) }",
        "interface Sink<T> { fun put(vararg values: T) }; interface Child<T>: Sink<T>; fun check(value: Child<*>) { value.put(stop(), Any()) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T>; fun check(value: Child<in String>) { value.put(Any()) }",
    ])
    func bottomArgumentsDoNotHideOtherInvalidWrites(source: String) throws {
        try check(source, accepted: false)
    }

    @Test(arguments: [
        "interface Cell<T> { fun put(value: T); fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<in String>): Any? { value.put(\"one\"); return value.get() }",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<out Number>): Number = value.get()",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<String>): String = value.get()",
        "interface Cell<out T> { fun put(value: @UnsafeVariance T): T }; interface Child<out T>: Cell<T>; fun check(value: Child<*>): Any? = value.put(Any())",
    ])
    func inheritedReadsAndUnsafeVarianceKeepTheirBounds(source: String) throws {
        try check(source, accepted: true)
    }

    @Test(arguments: [
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T>; fun check(value: Child<in String>): String = value.get()",
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T?>; fun check(value: Child<out Number>): Number = value.get()",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<out Number>) { value.put(1) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(Any()) }",
    ])
    func inheritedProjectionsDoNotWidenWritesOrNarrowReads(source: String) throws {
        try check(source, accepted: false)
    }

    @Test(arguments: [
        "interface Cell<T> { fun get(): T }; interface Child<T>: Cell<T?>; fun check(value: Child<out Number>): Number? = value.get()",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<out Number>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(null) }",
        "interface Sink<T> { fun put(value: T) }; interface Child<T>: Sink<T?>; fun check(value: Child<*>) { value.put(nullableStop()) }",
    ])
    func explicitlyNullableSupertypeInputsKeepNullWritable(source: String) throws {
        try check(source, accepted: true)
    }

    private func check(_ source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource("""
        fun stop(): Nothing = throw IllegalStateException()
        fun nullableStop(): Nothing? = null
        \(source)
        """, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError != accepted, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ProjectedReceiverCaptureIdentityTests {
    @Test
    func repeatedProjectionCaptureIsReflexiveButIndependentCapturesAreNot() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let receiver = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 2),
            args: [.out(types.stringType)]
        )))

        let first = types.makeProjectedReceiverCapture(
            receiverType: receiver,
            parameter: parameter,
            lower: types.nothingType,
            upper: types.stringType,
            writeForbidden: true,
            argumentIndex: 0
        )
        let repeated = types.makeProjectedReceiverCapture(
            receiverType: receiver,
            parameter: parameter,
            lower: types.nothingType,
            upper: types.stringType,
            writeForbidden: true,
            argumentIndex: 0
        )
        #expect(first != repeated)
        #expect(types.isSubtype(first, repeated))
        #expect(types.isSubtype(repeated, first))

        let otherReceiver = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 3),
            args: [.out(types.stringType)]
        )))
        let independentProjection = types.makeProjectedReceiverCapture(
            receiverType: otherReceiver,
            parameter: parameter,
            lower: types.nothingType,
            upper: types.stringType,
            writeForbidden: true,
            argumentIndex: 0
        )
        let independentCapture = types.makeCapturedType(
            parameter: parameter,
            lower: types.nothingType,
            upper: types.stringType,
            writeForbidden: true
        )
        #expect(!types.isSubtype(first, independentProjection))
        #expect(!types.isSubtype(first, independentCapture))
    }

    @Test
    func workerMergeRemapsCapturedBoundsAndProjectionOrigin() throws {
        let types = TypeSystem()
        let worker = types.makeSemaWorkerTypes()
        let prefix = worker.internedTypeCount
        let receiver = worker.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 10))))
        let captured = worker.makeProjectedReceiverCapture(
            receiverType: receiver,
            parameter: SymbolID(rawValue: 11),
            lower: worker.nothingType,
            upper: receiver,
            writeForbidden: true,
            argumentIndex: 0
        )

        _ = types.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 12))))
        let mapping = types.mergeWorkerTypes(worker.workerTypeKinds(since: prefix), startingAt: prefix)
        let canonicalReceiver = try #require(mapping[receiver])
        let canonicalCapture = try #require(mapping[captured])
        guard case let .typeParam(parameter) = types.kind(of: canonicalCapture),
              let bounds = parameter.capture
        else {
            Issue.record("Expected the merged type to remain a captured type parameter.")
            return
        }

        #expect(bounds.upper == canonicalReceiver)
        #expect(bounds.origin?.receiverType == canonicalReceiver)
    }
}

@Suite
struct LexicalNestedTypeResolutionTests {
    private func context(_ source: String) -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["/lexical-nested-type/input.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: ctx.options.inputs[0], contents: Data(source.utf8))
        return ctx
    }

    @Test(arguments: [true, false], ["", "package model"])
    func qualifiedNestedReturnAnnotationResolves(memberFirst: Bool, packageLine: String) throws {
        let nested = """
        private sealed interface Slot {
            data class Closed(val cause: Throwable?) : Slot
        }
        """
        let member = "private fun closed(cause: Throwable?): Slot.Closed = Slot.Closed(cause)"
        let source = """
        \(packageLine)
        class Ch {
            \((memberFirst ? [member, nested] : [nested, member]).joined(separator: "\n"))
        }
        fun main() {}
        """
        let ctx = context(source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let prefix = packageLine.isEmpty ? [] : ["model"]
        try expectSignature(["Ch", "closed"], returns: ["Ch", "Slot", "Closed"], prefix: prefix, in: ctx)
    }

    @Test
    func enclosingRootWinsOverPackageRootAndPreservesArguments() throws {
        let ctx = context("""
        package model
        class Slot { class Closed<T> }
        class Ch {
            interface Slot { class Closed<T> }
            class Inner {
                fun closed(value: Slot.Closed<String>?): Slot.Closed<String>? = value
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let signature = try expectSignature(
            ["Ch", "Inner", "closed"], returns: ["Ch", "Slot", "Closed"], prefix: ["model"], in: ctx
        )
        let sema = try #require(ctx.sema)
        #expect(signature.parameterTypes == [signature.returnType])
        guard case let .classType(type) = sema.types.kind(of: signature.returnType) else { return }
        #expect(type.nullability == .nullable)
        #expect(type.args == [.invariant(sema.types.stringType)])
    }

    @Test
    func missingLexicalNestedMemberFallsBackToPackageRoot() throws {
        let ctx = context("""
        class Slot { class Closed }
        class Ch {
            interface Slot
            fun closed(value: Slot.Closed): Slot.Closed = value
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try expectSignature(["Ch", "closed"], returns: ["Slot", "Closed"], prefix: [], in: ctx)
    }

    @Test
    func missingQualifierDoesNotBindAnUnrelatedNestedType() throws {
        let ctx = context("""
        class Other { class Closed }
        class Ch {
            interface Slot
            fun closed(value: Slot.Closed): Slot.Closed = value
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
    }

    @Test
    func missingJavaLangObjectResolvesToKotlinAny() throws {
        let facade = """
        package java.lang
        public typealias Object = kotlin.Any
        """
        let consumer = """
        class Monitor
        fun box(): String {
            val obj = Monitor() as java.lang.Object
            return "OK"
        }
        fun javaLangObjectType(value: Monitor): java.lang.Object = value
        fun kotlinAnyType(value: Monitor): Any = value
        fun nullableJavaLangObjectType(value: Monitor): java.lang.Object? = value
        fun nullableAnyType(value: Monitor): Any? = value
        """
        try withTemporaryFiles(contents: [facade, consumer]) { inputs in
            let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = ctx.sourceManager.addFile(path: inputs[0], contents: Data(facade.utf8), origin: .bundledStdlib)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let javaLangObject = try #require(
                ctx.symbol("java.lang.Object")
            )
            let kotlinAny = try #require(ctx.symbol("kotlinAnyType"))
            let javaLangObjectSymbol = try #require(sema.symbols.symbol(javaLangObject))
            let nullableJavaLangObject = try #require(
                ctx.symbol("nullableJavaLangObjectType")
            )
            let nullableAny = try #require(
                ctx.symbol("nullableAnyType")
            )
            let javaLangObjectFunction = try #require(
                ctx.symbol("javaLangObjectType")
            )
            let javaLangObjectSignature = try #require(sema.symbols.functionSignature(for: javaLangObjectFunction))
            let kotlinAnySignature = try #require(sema.symbols.functionSignature(for: kotlinAny))
            let nullableJavaLangObjectSignature = try #require(
                sema.symbols.functionSignature(for: nullableJavaLangObject)
            )
            let nullableAnySignature = try #require(
                sema.symbols.functionSignature(for: nullableAny)
            )

            #expect(javaLangObjectSymbol.kind == .typeAlias)
            #expect(javaLangObjectSignature.returnType == sema.types.anyType)
            #expect(javaLangObjectSignature.returnType == kotlinAnySignature.returnType)
            #expect(nullableJavaLangObjectSignature.returnType == nullableAnySignature.returnType)
        }
    }

    @discardableResult
    private func expectSignature(
        _ function: [String], returns target: [String], prefix: [String], in ctx: CompilationContext
    ) throws -> FunctionSignature {
        let sema = try #require(ctx.sema)
        let symbol = try #require(sema.symbols.lookup(fqName: (prefix + function).map(ctx.interner.intern)))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        guard case let .classType(type) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected a nominal return type")
            throw CompilerPipelineError.invalidInput("Expected a nominal return type")
        }
        #expect(sema.symbols.symbol(type.classSymbol)?.fqName == (prefix + target).map(ctx.interner.intern))
        return signature
    }
}

@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct BoundedLinkedHashMapConstructorInferenceTests {
    @Test
    func incompatibleNestedFactoryKeepsEachGenuineDiagnosticOnceOnJVM() throws {
        let context = makeContextFromSource("""
        class Bag<T>(val element: T)

        fun <T, R, M : MutableList<in R>> Bag<T>.populate(destination: M, transform: (T) -> R): M {
            destination.add(transform(element))
            return destination
        }

        fun main() {
            Bag("abc").populate(mutableMapOf()) { it.length }
        }
        """, emit: .jvmClass, includeStdlib: true)
        try JVMPreparationPhase().run(context)
        try runSema(context)

        #expect(context.errorDiagnostics.map(\.code).sorted()
            == ["KSWIFTK-SEMA-INFER", "KSWIFTK-TYPE-0001"])
    }

    @Test func nestedMapUpperBoundInfersLinkedHashMapTypeArguments() throws {
        let ctx = try semaContext(from: """
        fun <T, K, M : MutableMap<in K, MutableList<T>>>
            Iterable<T>.tryGroupByTo(destination: M, key: (T) -> K): M = destination

        class InferenceResult<out V, out E>(val value: V)

        fun <T, K, E, M : MutableMap<in K, MutableList<T>>> Iterable<T>.tryGroupByToWrapped(
            destination: M,
            key: (T) -> InferenceResult<K, E>
        ): InferenceResult<M, E> = InferenceResult(destination)

        fun <T, K, V, E, M : MutableMap<in K, MutableList<V>>> Iterable<T>.tryGroupByToWrapped(
            destination: M,
            key: (T) -> InferenceResult<K, E>,
            value: (T) -> InferenceResult<V, E>
        ): InferenceResult<M, E> = InferenceResult(destination)

        fun <T, K, E> Iterable<T>.wrappedTryGroupBy(
            key: (T) -> InferenceResult<K, E>
        ): InferenceResult<Map<K, List<T>>, E> =
            tryGroupByToWrapped(LinkedHashMap(), key)

        fun <T, K, V, E> Iterable<T>.wrappedTryGroupBy(
            key: (T) -> InferenceResult<K, E>,
            value: (T) -> InferenceResult<V, E>
        ): InferenceResult<Map<K, List<V>>, E> =
            tryGroupByToWrapped(LinkedHashMap(), key, value)

        fun <T, K> Iterable<T>.tryGroupBy(key: (T) -> K) =
            tryGroupByTo(LinkedHashMap(), key)

        fun <T, K> Iterable<T>.tryGroupByWithExplicitConstructorArguments(key: (T) -> K) =
            tryGroupByTo(LinkedHashMap<K, MutableList<T>>(), key)

        fun <T, K> Iterable<T>.tryGroupByWithExplicitHelperArguments(key: (T) -> K) =
            tryGroupByTo<T, K, LinkedHashMap<K, MutableList<T>>>(LinkedHashMap(), key)

        fun <T, K> Iterable<T>.invalidTryGroupBy(key: (T) -> K) =
            tryGroupByTo(LinkedHashMap<K, String>(), key)

        fun <T, C : MutableCollection<in T>> Iterable<T>.consumeCollection(destination: C): C = destination
        fun <T> Iterable<T>.arrayListControl() = consumeCollection(ArrayList())
        """, expecting: [.error(count: 1)], includeStdlib: true)
        let errors = ctx.errorDiagnostics

        let sema = try #require(ctx.sema)
        #expect(errors.count == 1, "Expected only the incompatible value type to fail: \(errors)")

        let tryGroupBy = try #require(ctx.symbol("tryGroupBy"))
        let signature = try #require(sema.symbols.functionSignature(for: tryGroupBy))
        guard case let .classType(inferredMapType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected tryGroupBy to infer a LinkedHashMap return type")
            return
        }
        let linkedHashMapFQName = ["kotlin", "collections", "LinkedHashMap"].map(ctx.interner.intern)
        let mutableListFQName = ["kotlin", "collections", "MutableList"].map(ctx.interner.intern)
        #expect(sema.symbols.symbol(inferredMapType.classSymbol)?.fqName == linkedHashMapFQName)
        guard inferredMapType.args.count == 2,
              case let .invariant(inferredValueType) = inferredMapType.args[1],
              case let .classType(inferredListType) = sema.types.kind(of: inferredValueType)
        else {
            Issue.record("Expected LinkedHashMap<K, MutableList<T>>")
            return
        }
        #expect(sema.symbols.symbol(inferredListType.classSymbol)?.fqName == mutableListFQName)
    }
}

@Suite
struct BoundedTypeParameterLambdaReturnInferenceTests {
    @Test func testBoundedTypeParameterInfersFromNullableLambdaBody() throws {
        let source = """
        fun <R : Any> String.firstTransformed(transform: (Char) -> R?): R? {
            var i = 0
            while (i < length) {
                val transformed = transform(this[i])
                if (transformed != null) return transformed
                i++
            }
            return null
        }

        fun main() {
            println("abc".firstTransformed { c -> if (c == 'b') 1 else null })
            println("abc".firstTransformed { c -> if (c == 'b') c else null })
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-INFER", in: ctx)
            #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func testBoundedTypeParameterStillRejectsBodyOutsideUpperBound() throws {
        let source = """
        fun <R : Number> pick(transform: (Int) -> R): R = transform(1)

        fun main() {
            println(pick { "not a number" })
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected a diagnostic for a body outside R's upper bound")
    }
}

@Suite
struct TreeCollectionComparatorResolutionTests {
    @Test
    func jvmTreeSetAndTreeMapComparatorOverridesResolve() throws {
        let source = """
        fun <T> compareBy(selector: (T) -> Comparable<*>?): Comparator<T> = null!!

        fun main() {
            val ts = java.util.TreeSet(compareBy<Int> { it })
            println(ts.comparator())
            val tm: java.util.TreeMap<Int, Int> = java.util.TreeMap(compareBy<Int> { it })
            println(tm.comparator())
        }
        """
        let context = makeContextFromSource(source, emit: .jvmJar, includeStdlib: true)
        try JVMPreparationPhase().run(context)
        try runSema(context)

        let errors = context.errorDiagnostics
        #expect(errors.isEmpty, "Expected JVM TreeSet/TreeMap comparator overrides to resolve: \(errors)")
    }
}

@Suite
struct DistinctSingletonIdentityTests {
    @Test(arguments: ["===", "!=="])
    func rejectsDistinctAnonymousObjectTypes(op: String) throws {
        let context = try semaContext(from: """
        fun comparisons() {
            val first = object { val x = 1 }
            val second = object { val x = 1 }
            val same = first
            first \(op) second
            same \(op) first
            first == second
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)

        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "Only distinct anonymous object types should be rejected: \(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0471" })
        #expect(errors.first?.message.contains("unrelated anonymous object types") == true)
    }

    @Test(arguments: ["===", "!=="])
    func rejectsDistinctSingletonTypesExceptSharedNull(op: String) throws {
        let context = try semaContext(from: """
        object A
        object B
        typealias AliasA = A
        fun direct() = A \(op) B
        fun parameters(a: A, b: B) = a \(op) b
        fun aliases(a: AliasA, b: B) = a \(op) b
        fun leftNullable(a: A?, b: B) = a \(op) b
        fun rightNullable(a: A, b: B?) = a \(op) b
        fun bothNullable(a: A?, b: B?) = a \(op) b
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0471", atLeast: true)], includeStdlib: true)
        let errors = context.errorDiagnostics
        #expect(errors.count == 5, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0471" && $0.message.contains("unrelated singleton types") })
    }

    @Test(arguments: ["===", "!=="])
    func preservesSameSingletonNullWidenedAndSmartCastTypes(op: String) throws {
        let context = try semaContext(from: """
        sealed class Base
        object A: Base()
        object B: Base()
        fun same(a: A, b: A) = a \(op) b
        fun sharedNull(a: A?, b: B?) = a \(op) b
        fun nullRight(a: A) = a \(op) null
        fun erased(a: Any, b: Any) = a \(op) b
        fun base(a: Base, b: Base) = a \(op) b
        fun cast() = (A as Any) \(op) (B as Any)
        fun narrowed(a: Any, b: Any): Boolean {
            if (a is A && b is B) return a \(op) b
            return false
        }
        """, includeStdlib: true)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct FixedFactoryMemberFallbackTests {
    @Test(arguments: ["Token", "makeToken"])
    func fixedFactoryArgumentFallsThroughInapplicableMember(factory: String) throws {
        let ctx = makeContext("""
        class Token(val value: Int)
        fun \(factory)(): Token = Token(1)
        class Receiver { fun pick(value: Int): Int = 0 }
        fun Receiver.pick(value: Token): Int = value.value
        fun use(receiver: Receiver): Int = receiver.pick(\(factory)())
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("pick")
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy {
            sema.symbols.symbol($0.chosenCallee)?.fqName == [ctx.interner.intern("pick")]
                && sema.symbols.functionSignature(for: $0.chosenCallee)?.receiverType != nil
        })
    }

    @Test
    func genericFactoryStillReceivesApplicableMemberContext() throws {
        let ctx = makeContext("""
        class Box<T>
        fun <T> makeBox(): Box<T> = Box<T>()
        class Receiver { fun pick(value: Box<String>): Int = 1 }
        fun Receiver.pick(value: Box<Int>): Int = 2
        fun use(receiver: Receiver): Int = receiver.pick(makeBox())
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("pick")
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy {
            sema.symbols.symbol($0.chosenCallee)?.fqName == [
                ctx.interner.intern("Receiver"), ctx.interner.intern("pick"),
            ]
        })
    }

    @Test
    func fixedFactoryCannotSatisfyIncompatibleMemberWithoutExtension() throws {
        let ctx = makeContext("""
        class Token(val value: Int)
        fun makeToken(): Token = Token(1)
        class Receiver { fun pick(value: Int): Int = 0 }
        fun use(receiver: Receiver): Int = receiver.pick(makeToken())
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
    }

    private func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

@Suite
struct HiddenDeprecationFactoryTests {
    @Test
    func hiddenFactoryDoesNotShadowConstructor() throws {
        let source = """
        class Token(val value: Int)
        @Deprecated("compatibility", level = DeprecationLevel.HIDDEN)
        fun Token(value: Int): Token = Token(value)
        fun read(): Int = Token(7).value
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        assertNoDiagnostic("KSWIFTK-SEMA-DEPRECATED", in: ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func hiddenConstructorDoesNotConflictWithFactory() throws {
        _ = try semaContext(from: """
        class Token @Deprecated("compatibility", level = DeprecationLevel.HIDDEN) constructor(val value: Int)
        fun Token(value: Int): Token = null as Token
        """, includeStdlib: false)
    }

    @Test
    func hiddenFunctionCannotBeCalled() throws {
        let source = """
        @Deprecated("compatibility", level = DeprecationLevel.HIDDEN)
        fun removed(): Int = 7
        fun main() { println(removed()) }
        """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct AssociatePrivateSubclassPairInferenceTests {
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
    func unrelatedAssociateValuesStillJoinToAny() throws {
        let errors = try semaErrors("""
        class Solver {
            private abstract class Module(val name: String)
            private class A : Module("a")
            private class Other(val label: String)

            fun probe(flag: Boolean): String {
                val modules = listOf(flag).associate {
                    if (it) "module" to A() else "other" to Other("other")
                }
                return modules.values.joinToString { it.name }
            }
        }
        """, allowDefaultStdlibLibrary: true)
        #expect(
            errors.contains { $0.contains("Unresolved") && $0.contains("'name'") },
            "Unrelated values must not gain Module.name: \(errors)"
        )
    }
}

@Suite
struct ArrayMemberSourceBackedValidationTests {
    private func runSemaOn(_ source: String, includeStdlib: Bool = true) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: includeStdlib)
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    @Test func mismatchedCopyIntoDestinationIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = arrayOf("x", "y")
            a.copyInto(dst)
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func copyIntoPrimitiveDestinationIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = IntArray(2)
            a.copyInto(dst)
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedCopyOfSizeIsRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            println(a.copyOf("x"))
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedCopyOfRangeBoundsAreRejected() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            println(a.copyOfRange("x", 1))
        }
        """)
        #expect(ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func mismatchedContainsElementIsRejected() {
        for decl in ["arrayOf(1, 2)", "intArrayOf(1, 2)"] {
            let ctx = runSemaOn("""
            fun main() {
                val a = \(decl)
                println(a.contains("x"))
            }
            """)
            #expect(ctx.diagnostics.hasError, "\(decl) diagnostics: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test func validCallsStillCompile() {
        let ctx = runSemaOn("""
        fun main() {
            val a = arrayOf(1, 2)
            val dst = arrayOf(0, 0)
            a.copyInto(dst)
            println(a.copyOf(4))
            println(a.copyOfRange(0, 1))
            println(a.contains(2))
            println(a.contains(9))
            val star: Array<*> = arrayOf(1)
            val anyDst: Array<Any?> = arrayOf("x", "y")
            star.copyInto(anyDst)
            val ia = intArrayOf(1, 2)
            println(ia.contains(2))
            val idst = IntArray(2)
            ia.copyInto(idst)
        }
        """)
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test func copyOfRequiresADeclarationWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun generic(strings: Array<String>): Array<String> = strings.copyOf()
        fun primitive(numbers: IntArray): IntArray = numbers.copyOf()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'copyOf'", count: 2)], includeStdlib: false)
    }

    @Test func declaredReceiverOnlyCopyOfPreservesAllArrayTypes() throws {
        let arrayTypes = ["Array<String>", "ByteArray", "ShortArray", "IntArray", "LongArray", "CharArray",
                          "BooleanArray", "FloatArray", "DoubleArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray"]
        let source = "@file:OptIn(ExperimentalUnsignedTypes::class)\n" + arrayTypes.enumerated().map { index, array in
            "fun copy\(index)(values: \(array)): \(array) = values.copyOf()"
        }.joined(separator: "\n")
        let context = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let names = KnownCompilerNames(interner: context.interner)
        let calls = memberCallExprIDs(named: "copyOf", in: ast, interner: context.interner)
            .filter { isUserSourceExpr($0, in: context) }
        try #require(calls.count == arrayTypes.count)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [names.kotlin, names.collections, names.copyOf])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.receiverType != nil)
            #expect(signature.parameterTypes.isEmpty)
        }
    }

    @Test func receiverOnlyUserCopyOfUsesOrdinaryExtensionWithoutStdlib() throws {
        let context = try semaContext(from: """
        fun IntArray.copyOf(): Int = 7
        fun local(values: IntArray): Int = values.copyOf()
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(memberCallExprIDs(named: "copyOf", in: ast, interner: context.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.fqName == [context.interner.intern("copyOf")])
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
    }

    @Test func copyOfSizeRequiresADeclarationWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun generic(values: Array<String>): Array<String?> = values.copyOf(newSize = 2)
        fun primitive(values: IntArray): IntArray = values.copyOf(2)
        fun wrongSize(values: Array<String>) = values.copyOf("x")
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'copyOf'", count: 3)], includeStdlib: false)
    }

    @Test func declaredCopyOfSizeKeepsNullableGenericElements() throws {
        let context = try semaContext(from: """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun verify(values: Array<String>, signed: IntArray, unsigned: ULongArray) {
            val padded: Array<String?> = values.copyOf(newSize = 3)
            val signedCopy: IntArray = signed.copyOf(3)
            val unsignedCopy: ULongArray = unsigned.copyOf(3)
        }
        """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = memberCallExprIDs(
            named: "copyOf", in: ast, path: context.inputPath(), ctx: context, interner: context.interner
        )
        let fqName = ["kotlin", "collections", "copyOf"].map(context.interner.intern)
        #expect(calls.count == 3)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName == fqName)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
        }
    }

    @Test func lexicalCopyOfSizeWorksWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun lexical(values: Array<String>): Int {
            fun Array<String>.copyOf(newSize: Int): Int = newSize
            return values.copyOf(newSize = 3)
        }
        """, includeStdlib: false)
    }

    @Test func copyOfRangeRequiresADeclarationWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun generic(values: Array<String>): Array<String> = values.copyOfRange(fromIndex = 0, toIndex = 1)
        fun primitive(values: IntArray): IntArray = values.copyOfRange(0, 1)
        fun safe(values: LongArray?): LongArray? = values?.copyOfRange(0, 1)
        fun wrongBound(values: Array<String>) = values.copyOfRange("x", 1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'copyOfRange'", count: 4)], includeStdlib: false)
    }

    @Test func declaredCopyOfRangeBindsAllArrayFamilies() throws {
        let arrays = [
            "Array<String>", "BooleanArray", "ByteArray", "CharArray",
            "DoubleArray", "FloatArray", "IntArray", "LongArray", "ShortArray",
            "UByteArray", "UShortArray", "UIntArray", "ULongArray",
        ]
        let source = arrays.enumerated().map { index, array in
            "fun copy\(index)(values: \(array)): \(array) = values.copyOfRange(toIndex = 1, fromIndex = 0)"
        }.joined(separator: "\n")
        let context = try semaContext(from: source, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = memberCallExprIDs(
            named: "copyOfRange", in: ast, path: context.inputPath(), ctx: context, interner: context.interner
        )
        #expect(calls.count == arrays.count)
        let fqName = ["kotlin", "collections", "copyOfRange"].map(context.interner.intern)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName == fqName)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(!sema.symbols.isSyntheticStubSymbol(callee))
        }
    }

    @Test func lexicalCopyOfRangeWorksWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun lexical(values: Array<String>): String {
            fun Array<String>.copyOfRange(label: String): String = label
            return values.copyOfRange("lexical")
        }
        """, includeStdlib: false)
    }

    @Test func copyOfInitializerRequiresADeclarationWithoutBundledExtensions() throws {
        _ = try semaContext(from: """
        fun verify(strings: Array<String>, numbers: IntArray) {
            val primitiveInit = numbers.copyOf(4) { index -> index + 1 }
            val genericInit = strings.copyOf(4) { _ -> "new" }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "copyOf", count: 2)], includeStdlib: false)
    }

    @Test func declaredCopyOfInitializerStillBindsItsCallback() throws {
        let context = try semaContext(from: """
        @OptIn(ExperimentalStdlibApi::class, ExperimentalUnsignedTypes::class)
        fun arrays(strings: Array<String>, numbers: IntArray, unsigned: UIntArray) {
            val generic: Array<String> = strings.copyOf(newSize = 4, init = { _ -> "new" })
            val primitive: IntArray = numbers.copyOf(4) { index -> index + 1 }
            val unsignedCopy: UIntArray = unsigned.copyOf(4) { index -> index.toUInt() }
        }
        """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let names = KnownCompilerNames(interner: context.interner)
        let calls = memberCallExprIDs(named: "copyOf", in: ast, interner: context.interner)
            .filter { isUserSourceExpr($0, in: context) }
        try #require(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName == [names.kotlin, names.collections, names.copyOf])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call),
                  let initializer = args.last,
                  let type = sema.bindings.exprType(for: initializer.expr),
                  case let .functionType(function) = sema.types.kind(of: type)
            else {
                Issue.record("Expected an ordinary declared copyOf initializer")
                continue
            }
            #expect(function.params == [sema.types.intType])
        }
    }

    @Test func userDefinedCopyOfInitializerWorksWithoutBundledExtensions() throws {
        let context = try semaContext(from: """
        fun IntArray.copyOf(newSize: Int, init: (Int) -> Int): IntArray = this
        fun verify(numbers: IntArray): IntArray = numbers.copyOf(4) { index -> index + 1 }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(memberCallExprIDs(named: "copyOf", in: ast, interner: context.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.fqName == [context.interner.intern("copyOf")])
    }

    @Test func userDefinedCopyOfExtensionWinsOverArrayFallback() {
        let ctx = runSemaOn("""
        fun Array<String>.copyOf(label: String): String = label
        fun verify(strings: Array<String>): String = strings.copyOf("user")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ArrayDeclaredCopyIntoTests {
    @Test
    func copyIntoBindsDeclaredDestinationForProjectedAndPrimitiveArrays() throws {
        let context = try semaContext(from: """
            fun projected(source: Array<out String>, destination: Array<Any?>): Array<Any?> =
                source.copyInto(destination, 0, 0, 1)
            fun primitive(source: IntArray, destination: IntArray): IntArray =
                source.copyInto(destination)
            """, includeStdlib: true)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let name = context.interner.intern("copyInto")
        let fqName = ["kotlin", "collections", "copyInto"].map(context.interner.intern)
        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, callee, _, _, range) = expr, callee == name,
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let call = ExprID(rawValue: Int32(index))
            let declaration = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(declaration)?.fqName == fqName)
            #expect(sema.symbols.isSourceBackedSymbol(declaration))
            count += 1
        }
        #expect(count == 2)
    }

    @Test
    func missingCopyIntoDeclarationIsDiagnosedBeforeLowering() throws {
        let context = makeContextFromSource("""
            fun copy(source: IntArray, destination: IntArray) {
                source.copyInto(destination)
            }
            """, includeStdlib: false)
        try runSema(context)
        #expect(context.errorDiagnostics.contains {
            $0.message.contains("copyInto") && $0.primaryRange.map {
                context.sourceManager.lineColumn(of: $0.start).line == 2
            } == true
        })
    }
}

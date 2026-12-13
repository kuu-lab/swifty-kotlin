@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct JVMUnsignedCollectionOperationsTests {
    @Test
    func unsignedComparableCollectionsAndArrayAggregatesResolve() throws {
        let source = """
        fun issueRepro() {
            println(listOf(3u, 1u, 2u).sorted())
            println(uintArrayOf(3u, 1u).max())
        }

        fun issueListRepro(): List<UInt> = listOf(3u, 1u, 2u).sorted()
        fun issueArrayRepro(): UInt = uintArrayOf(3u, 1u).max()

        fun sortedUByteList(values: List<UByte>): List<UByte> = values.sorted()
        fun sortedUShortList(values: List<UShort>): List<UShort> = values.sorted()
        fun sortedUIntList(values: List<UInt>): List<UInt> = values.sorted()
        fun sortedULongList(values: List<ULong>): List<ULong> = values.sorted()

        fun sortedUByteArray(values: UByteArray): List<UByte> = values.sorted()
        fun sortedDescendingUByteArray(values: UByteArray): List<UByte> = values.sortedDescending()
        fun sortedCopyUByteArray(values: UByteArray): UByteArray = values.sortedArray()
        fun sortedDescendingCopyUByteArray(values: UByteArray): UByteArray = values.sortedArrayDescending()
        fun searchUByteArray(values: UByteArray, value: UByte): Int = values.binarySearch(value)
        fun sortedUShortArray(values: UShortArray): List<UShort> = values.sorted()
        fun sortedDescendingUShortArray(values: UShortArray): List<UShort> = values.sortedDescending()
        fun sortedCopyUShortArray(values: UShortArray): UShortArray = values.sortedArray()
        fun sortedDescendingCopyUShortArray(values: UShortArray): UShortArray = values.sortedArrayDescending()
        fun searchUShortArray(values: UShortArray, value: UShort): Int = values.binarySearch(value)
        fun sortedUIntArray(values: UIntArray): List<UInt> = values.sorted()
        fun sortedDescendingUIntArray(values: UIntArray): List<UInt> = values.sortedDescending()
        fun sortedCopyUIntArray(values: UIntArray): UIntArray = values.sortedArray()
        fun sortedDescendingCopyUIntArray(values: UIntArray): UIntArray = values.sortedArrayDescending()
        fun searchUIntArray(values: UIntArray, value: UInt): Int = values.binarySearch(value)
        fun sortedULongArray(values: ULongArray): List<ULong> = values.sorted()
        fun sortedDescendingULongArray(values: ULongArray): List<ULong> = values.sortedDescending()
        fun sortedCopyULongArray(values: ULongArray): ULongArray = values.sortedArray()
        fun sortedDescendingCopyULongArray(values: ULongArray): ULongArray = values.sortedArrayDescending()
        fun searchULongArray(values: ULongArray, value: ULong): Int = values.binarySearch(value)

        fun maxUByteArray(values: UByteArray): UByte = values.max()
        fun minUByteArray(values: UByteArray): UByte = values.min()
        fun maxOrNullUByteArray(values: UByteArray): UByte? = values.maxOrNull()
        fun minOrNullUByteArray(values: UByteArray): UByte? = values.minOrNull()
        fun maxUShortArray(values: UShortArray): UShort = values.max()
        fun minUShortArray(values: UShortArray): UShort = values.min()
        fun maxOrNullUShortArray(values: UShortArray): UShort? = values.maxOrNull()
        fun minOrNullUShortArray(values: UShortArray): UShort? = values.minOrNull()
        fun maxUIntArray(values: UIntArray): UInt = values.max()
        fun minUIntArray(values: UIntArray): UInt = values.min()
        fun maxOrNullUIntArray(values: UIntArray): UInt? = values.maxOrNull()
        fun minOrNullUIntArray(values: UIntArray): UInt? = values.minOrNull()
        fun maxULongArray(values: ULongArray): ULong = values.max()
        fun minULongArray(values: ULongArray): ULong = values.min()
        fun maxOrNullULongArray(values: ULongArray): ULong? = values.maxOrNull()
        fun minOrNullULongArray(values: ULongArray): ULong? = values.minOrNull()
        """
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], emit: .jvmJar, includeStdlib: true)
            try JVMPreparationPhase().run(context)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct JVMSumByTests {

    @Test
    func sumByAndSumByDoubleResolveOnJVM() throws {
        let context = makeContextFromSource(
            """
            fun total(s: String): Int = s.sumBy { it.code }
            fun totalDouble(s: String): Double = s.sumByDouble { it.code.toDouble() / 2.0 }
            fun sequenceTotal(s: CharSequence): Int = s.sumBy { it.code }
            fun sequenceTotalDouble(s: CharSequence): Double = s.sumByDouble { it.code.toDouble() }
            fun iterableTotal(v: Iterable<Int>): Int = v.sumBy { it * it }
            fun iterableTotalDouble(v: List<Int>): Double = v.sumByDouble { it.toDouble() }
            fun sequenceSumBy(v: Sequence<Int>): Int = v.sumBy { it + 1 }
            fun sequenceSumByDouble(v: Sequence<Int>): Double = v.sumByDouble { it.toDouble() }
            """,
            emit: .jvmJar,
            includeStdlib: true
        )
        try JVMPreparationPhase().run(context)
        try runSema(context)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "String/CharSequence/Iterable/Sequence sumBy and sumByDouble must resolve on the JVM backend: \(errors)")
    }

    @Test
    func arraySumByAndSumByDoubleResolveOnJVM() throws {
        let context = makeContextFromSource(
            """
            @OptIn(ExperimentalUnsignedTypes::class)
            fun probe(
                objects: Array<String>, ints: IntArray, doubles: DoubleArray, chars: CharArray,
                booleans: BooleanArray, uints: UIntArray, ulongs: ULongArray
            ) {
                val a: Int = objects.sumBy { it.length }
                val b: Int = ints.sumBy { -it }
                val c: Int = doubles.sumBy { it.toInt() }
                val d: Int = chars.sumBy { it.code }
                val e: Int = booleans.sumBy { if (it) 2 else 0 }
                val f: UInt = uints.sumBy { it * 3u }
                val g: UInt = ulongs.sumBy { it.toUInt() }
                val h: Double = objects.sumByDouble { it.length.toDouble() }
                val i: Double = ints.sumByDouble { it.toDouble() }
                val j: Double = uints.sumByDouble { it.toDouble() }
            }
            """,
            emit: .jvmJar,
            includeStdlib: true
        )
        try JVMPreparationPhase().run(context)
        try runSema(context)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Array/primitive/unsigned array sumBy and sumByDouble must resolve on the JVM backend: \(errors)")
    }
}

@Suite
struct JVMSerializableBoundTests {
    @Test
    func builtinValuesSatisfySerializableBoundsAndIsChecks() throws {
        let sources = [
            """
            import java.io.Serializable

            fun <T : Serializable> keep(value: T): T = value
            fun <T> compareAndKeep(value: T): T where T : Comparable<T>, T : Serializable = value

            interface List<out E>
            fun <T> listOf(value: T): List<T> = null!!

            fun keepArray(value: Array<Int>) { keep(value) }
            fun keepIntArray(value: IntArray) { keep(value) }

            fun check() {
                5 is Serializable
                2.5 is Serializable
                "s" is Serializable
                keep(5)
                keep(2.5)
                keep("s")
                compareAndKeep(5)
                listOf(1) is Serializable
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, emit: .jvmJar, includeStdlib: true)
            try JVMPreparationPhase().run(ctx)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct JVMCollectionBuilderAPITests {
    @Test(arguments: [
        "fun test() { val values = buildList { add(1) }; val value: Int = values[0] }",
        "fun test() { val values = buildMap { put(1, \"one\") }; val value: String? = values[1] }",
        "fun test() { val value: Int; buildList<Int> { value = 42 }; println(value) }",
        "fun test() { val value: String; buildMap<Int, String>(capacity = 0) { value = \"ok\" }; println(value) }",
    ])
    func acceptsInferredReceiversAndExactlyOnceInitialization(source: String) throws {
        try check(source, expectsError: false)
    }

    @Test(arguments: [
        "fun test() { buildList<Int> { add(\"wrong\") } }",
        "fun test() { buildMap<Int, String> { put(\"wrong\", 1) } }",
        "fun test() { val value: MutableList<Int> = buildList { add(1) } }",
        "fun test() { val value: Int; buildList<Int> { if (false) value = 42 }; println(value) }",
        "fun test() { buildMap<Int, String>(capacity = \"wrong\") { put(1, \"one\") } }",
    ])
    func rejectsInvalidElementsReadonlyAssignmentsAndConditionalInitialization(source: String) throws {
        try check(source, expectsError: true)
    }

    private func check(_ source: String, expectsError: Bool) throws {
        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(inputs: [path], emit: .jvmJar, includeStdlib: true)
            try JVMPreparationPhase().run(context)
            try runSema(context)
            #expect(context.diagnostics.hasError == expectsError, "\(context.diagnostics.diagnostics)")
            #expect(!context.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-ICE") })
        }
    }
}

@Suite
struct JVMCharTitlecaseTests {

    @Test
    func charTitlecaseReturnsStringAndRejectsStringReceiver() throws {
        let context = makeContextFromSource(
            """
            fun asciiTitlecase(): String = 'a'.titlecase()
            fun expandedTitlecase(): String = 'ß'.titlecase()
            fun stringTitlecase(): String = "a".titlecase()
            """,
            emit: .jvmJar,
            includeStdlib: true
        )
        try JVMPreparationPhase().run(context)
        try runSema(context)

        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "Expected only String.titlecase() to be rejected: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024")
        #expect(errors.first?.message.contains("titlecase") == true)
    }
}

@Suite
struct JvmRecordValidationTests {
    @Test(arguments: [false, true])
    func acceptsDataClassesAndResolvedAnnotations(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifact = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let sources = [
            """
            import kotlin.jvm.JvmRecord as Record
            interface Tag
            @Record data class Point(val x: Int, val y: Int) : Tag {
                val total: Int get() = x + y
                var computed: Int
                    get() = x
                    set(value) {}
                constructor() : this(0, 0)
                companion object { val count = 0 }
            }
            class Outer { @kotlin.jvm.JvmRecord data class Nested(val x: Int) }
            @JvmRecord data class PrivateConstructor private constructor(val x: Int)
            @JvmRecord value class FullValueRecord(val x: Int, val y: Int)
            """,
            """
            @Target(AnnotationTarget.CLASS)
            annotation class JvmRecord
            @JvmRecord class Other(val x: Int)
            """,
        ]
        for source in sources {
            let ctx = try semaContext(from: source, frontendFlags: ["full-value-classes"], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func rejectsInvalidRecordShapes(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifact = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let source = """
        @JvmRecord class NotData(val x: Int)
        @JvmRecord data class Mutable(var x: Int)
        @JvmRecord data class AdditionalField(val x: Int) { val y: Int = x }
        @JvmRecord data class DelegatedField(val x: Int) { val y: Int by lazy { x } }
        @JvmRecord data class GetterField(val x: Int) {
            val y: Int = x
                get() = field
        }
        @JvmRecord data class SetterField(val x: Int) {
            var y: Int = x
                get() = x
                set(value) { field = value }
        }
        open class Base
        @JvmRecord data class Inherits(val x: Int) : Base()
        @JvmRecord data class ExplicitAny(val x: Int) : Any()
        interface Tag
        @JvmRecord data class Delegates(val x: Int, val tag: Tag) : Tag by tag
        @JvmRecord interface NotAClass
        fun local() { @JvmRecord data class Local(val x: Int) }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-JVM-RECORD", atLeast: true)], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
        #expect(errors.count == 11, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let classNames = ["NotData", "Mutable", "AdditionalField", "DelegatedField", "GetterField",
                          "SetterField", "Inherits", "ExplicitAny", "Delegates", "Local"]
        for name in classNames {
            let declaration = try #require(ast.arena.decls.compactMap { decl -> ClassDecl? in
                guard case let .classDecl(record) = decl, ctx.interner.resolve(record.name) == name else { return nil }
                return record
            }.first)
            #expect(errors.filter { error in
                error.primaryRange.map { declaration.range.contains($0) } ?? false
            }.count == 1, "Expected one @JvmRecord error for \(name): \(errors)")
        }
        let interface = try #require(ast.arena.decls.compactMap { decl -> InterfaceDecl? in
            guard case let .interfaceDecl(value) = decl, ctx.interner.resolve(value.name) == "NotAClass" else { return nil }
            return value
        }.first)
        #expect(errors.filter { error in
            error.primaryRange.map { interface.range.contains($0) } ?? false
        }.count == 1, "Expected one @JvmRecord error for NotAClass: \(errors)")
    }

    @Test(arguments: [false, true])
    func deferredValidationPreservesOtherAnnotationChecks(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifact = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let source = """
        import kotlin.jvm.JvmRecord as Record
        @Target(AnnotationTarget.FUNCTION) annotation class OnlyFunction
        @Target(AnnotationTarget.CLASS) annotation class Once

        @Record @OnlyFunction data class BadClassTarget(val x: Int)
        @Record data class BadMemberTarget(val x: Int) {
            @OnlyFunction val computed: Int get() = x
        }
        @Record data class Container(val x: Int) {
            @Record @OnlyFunction data class Nested(val y: Int)
        }
        @Record @Once @Once data class RepeatedOther(val x: Int)
        @Record @Record data class RepeatedRecord(val x: Int)
        @Record data class ShadowField(val x: Int) {
            val computed: Int get() { val field = x + 1; return field }
        }
        @Record class InvalidAlias(val x: Int)
        @kotlin.jvm.JvmRecord class InvalidQualified(val x: Int)
        fun local() { @Record data class Local(val x: Int) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            let diagnostics = ctx.diagnostics.diagnostics
            let records = diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
            #expect(records.count == 3, "\(diagnostics)")
            #expect(records.filter { $0.message.contains("data or full value") }.count == 2, "\(records)")
            #expect(records.filter { $0.message.contains("local class") }.count == 1, "\(records)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 3, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE" }.count == 2, "\(diagnostics)")
        }
    }

    private func makeNoStdlibContext(
        _ sources: [String],
        emit: EmitMode = .kirDump,
        jvmTarget: JVMTarget? = nil
    ) -> CompilationContext {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
        let context = makeCompilationContext(
            inputs: paths,
            emit: emit,
            includeStdlib: false,
            jvmTarget: jvmTarget
        )
        for (path, source) in zip(paths, sources) {
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        return context
    }

    private func makeJvmRecordNoStdlibContext(
        _ source: String,
        emit: EmitMode = .kirDump,
        jvmTarget: JVMTarget? = nil
    ) -> CompilationContext {
        makeNoStdlibContext([
            "package kotlin.jvm\nannotation class JvmRecord",
            "import kotlin.jvm.JvmRecord\n" + source,
        ], emit: emit, jvmTarget: jvmTarget)
    }

    @Test
    func jvmTargetGateAndRecordShapeDiagnostics() throws {
        let target15 = makeJvmRecordNoStdlibContext(
            "@JvmRecord data class TargetGate(val x: Int)",
            emit: .jvmClass,
            jvmTarget: .java15
        )
        try runSema(target15)
        let target15Errors = target15.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
        #expect(target15Errors.count == 1, "\(target15.diagnostics.diagnostics)")
        #expect(target15Errors.first?.message.contains("JVM target 16 or later") == true)

        let target16 = makeJvmRecordNoStdlibContext(
            "@JvmRecord data class TargetGate(val x: Int)",
            emit: .jvmClass,
            jvmTarget: .java16
        )
        try runSema(target16)
        #expect(!target16.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }, "\(target16.diagnostics.diagnostics)")

        let inner = makeJvmRecordNoStdlibContext("""
        class Outer {
            @JvmRecord inner data class InnerRecord(val x: Int)
        }
        """)
        try runSema(inner)
        let innerErrors = inner.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
        #expect(innerErrors.count == 1, "\(inner.diagnostics.diagnostics)")
        #expect(innerErrors.first?.message.contains("final, non-inner") == true)
    }

    @Test
    func compositeDiagnosticsPreserveDeclarationOrder() throws {
        let ctx = makeJvmRecordNoStdlibContext("""
        open class Base
        interface Tag

        @JvmRecord
        data class Composite(vararg var values: Int, val tag: Tag) : Base(), Tag by tag {
            val extra: Int = tag.hashCode()
        }

        @JvmRecord
        data class ValidVararg(val first: Int, vararg val rest: String)
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-JVM-RECORD" }
        #expect(errors.map(\.message) == [
            "@JvmRecord constructor properties must be val.",
            "Only the last @JvmRecord constructor parameter may be vararg.",
            "@JvmRecord cannot extend a class.",
            "@JvmRecord cannot delegate an interface.",
            "@JvmRecord cannot declare additional instance fields.",
        ], "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct JvmClassMappingTests {
    @Test(arguments: ["", "import kotlin.jvm.kotlin\nimport kotlin.jvm.javaPrimitiveType\nimport kotlin.jvm.javaObjectType", "import kotlin.jvm.*"])
    func preservesMappingContracts(imports: String) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        \(imports)
        fun mapped(type: java.lang.Class<String>): KClass<String> = type.kotlin
        fun primitive(type: KClass<Int>): java.lang.Class<Int>? = type.javaPrimitiveType
        fun objectType(type: KClass<Int>): java.lang.Class<Int> = type.javaObjectType
        fun <T : Any> generic(type: java.lang.Class<T>): KClass<T> = type.kotlin
        fun <T : Any> genericPrimitive(type: KClass<T>): java.lang.Class<T>? = type.javaPrimitiveType
        fun <T : Any> genericObject(type: KClass<T>): java.lang.Class<T> = type.javaObjectType
        fun javaType(type: java.lang.Class<String>): java.lang.Class<String> = type
        fun javaVoid(value: Void): java.lang.Void = value
        fun primitiveVoid(type: KClass<Void>): java.lang.Class<Void>? = type.javaPrimitiveType
        fun kotlinType(type: KClass<Int>): KClass<Int> = type
        fun objectClass(value: String): java.lang.Class<String> = value.javaClass
        fun main() {}
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun wrong(type: java.lang.Class<String>): KClass<Int> = type.kotlin",
        "fun wrong(type: KClass<Int>): java.lang.Class<Int> = type.javaPrimitiveType",
        "fun wrong(type: KClass<Int>): java.lang.Class<String>? = type.javaPrimitiveType",
        "fun wrong(type: KClass<Int>): java.lang.Class<String> = type.javaObjectType",
        "fun wrong(value: String) = value.kotlin",
        "fun wrong(value: String) = value.javaPrimitiveType",
        "fun wrong(value: String) = value.javaObjectType",
        "fun wrong(type: java.lang.Class<String>?) = type.kotlin",
        "fun wrong(type: KClass<Int>?) = type.javaPrimitiveType",
        "fun wrong(type: KClass<Int>?) = type.javaObjectType",
        "fun wrong(type: java.lang.Class<String?>) = type.kotlin",
    ])
    func rejectsInvalidMapping(source: String) throws {
        let ctx = try semaContext(from: "import kotlin.reflect.KClass\n" + source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, Comment(rawValue: source))
    }
}

@Suite
struct JvmSynchronizedAnnotationTests {
    @Test(arguments: [false, true])
    func functionAndAccessorTargetsResolve(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let ctx = try semaContext(
            from: """
        class Counter {
            var first = 0
                @Synchronized get
            var second = 0
                @Synchronized set
            @Synchronized fun method() = 1
            @get:Synchronized var third = 0
            @set:Synchronized var fourth = 0
        }
        @Synchronized fun topLevel() = 2
        """,
            includeStdlib: true,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classTargetRemainsInvalid() throws {
        let ctx = try semaContext(from: "@Synchronized class NotAValidTarget", expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
    }
}

@Suite
struct JvmStaticAccessorAnnotationTests {
    @Test(arguments: [false, true])
    func accessorTargetsAreAvailable(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let ctx = try semaContext(
            from: """
        object C {
            var first = 0
                @JvmStatic get
            var second = 0
                @JvmStatic set
            @JvmStatic var third = 0
            @JvmStatic fun method() = 1
        }
        """,
            includeStdlib: true,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classTargetRemainsInvalid() throws {
        let ctx = try semaContext(from: "@JvmStatic class NotAValidTarget", expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
    }
}

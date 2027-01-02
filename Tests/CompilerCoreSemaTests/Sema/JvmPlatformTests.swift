@testable import CompilerCore
import JVMFrontend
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

        let errors = context.errorDiagnostics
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

        let errors = context.errorDiagnostics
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

        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "Expected only String.titlecase() to be rejected: \(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0024")
        #expect(errors.first?.message.contains("titlecase") == true)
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
    @Test
    func functionAndAccessorTargetsResolve() throws {
        TestStdlibCache.shared.prepare()
        let artifactPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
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
    @Test
    func accessorTargetsAreAvailable() throws {
        TestStdlibCache.shared.prepare()
        let artifactPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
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


@Suite
struct JVMFileTemporaryLifecyclePlatformTests {
    @Test
    func temporaryFileFactoryAndLifecycleUseExactJdkMemberDescriptors() throws {
        let ctx = makeContextFromSource("""
        import java.io.File
        fun create(directory: File?): File = File.createTempFile("scope", null, directory)
        fun name(file: File): String = file.getName()
        fun parent(file: File): File? = file.getParentFile()
        fun canonicalPath(file: File): String = file.getCanonicalPath()
        fun isRegular(file: File): Boolean = file.isFile()
        fun isDirectory(file: File): Boolean = file.isDirectory()
        fun makeDirectory(file: File): Boolean = file.mkdir()
        fun remove(file: File): Boolean = file.delete()
        """, emit: .jvmJar, includeStdlib: false)
        try JVMPreparationPhase().run(ctx)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let imports = try #require(ctx.jvmImports as? JVMClasspathIndex)
        let ast = try #require(ctx.ast)
        let path = try #require(ctx.options.inputs.first)
        let expected: [String: String] = [
            "createTempFile": "(Ljava/lang/String;Ljava/lang/String;Ljava/io/File;)Ljava/io/File;",
            "getName": "()Ljava/lang/String;",
            "getParentFile": "()Ljava/io/File;",
            "getCanonicalPath": "()Ljava/lang/String;",
            "isFile": "()Z",
            "isDirectory": "()Z",
            "mkdir": "()Z",
            "delete": "()Z",
        ]
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return expected[ctx.interner.resolve(name)] != nil
        }
        try #require(calls.count == expected.count)
        var names: Set<String> = []
        for expression in calls {
            let binding = try #require(sema.bindings.callBinding(for: expression))
            let callee = binding.chosenCallee
            _ = try #require(sema.symbols.functionSignature(for: callee))
            let info = try #require(sema.symbols.symbol(callee))
            let name = ctx.interner.resolve(info.name)
            let method = try #require(imports.methods[callee])
            #expect(method.owner == "java/io/File")
            #expect(method.descriptor == expected[name])
            #expect(method.isStatic == (name == "createTempFile"))
            #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
                == "<kswiftk-jvm>/platform/java/io/File.kt")
            names.insert(name)
        }
        #expect(names == Set(expected.keys))
    }

    @Test
    func directoryProducerWithoutJdkClassfilesKeepsExactIOExceptionConstructor() throws {
        let options = CompilerOptions(moduleName: "DirectoryProducerContract", inputs: [],
            outputPath: "unused.jar", emit: .jvmJar, target: .hostDefault(),
            includeStdlib: false, stdlibOnly: true)
        let ctx = CompilationContext(options: options, sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(), interner: StringInterner())
        try JVMPreparationPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let index = try #require(ctx.jvmImports as? JVMClasspathIndex)
        let info = try #require(index.classes["java/io/IOException"])
        #expect(info.superclass == "java/lang/Exception")
        #expect(info.flags == 0x0001)
        let constructor = try #require(info.methods.first { $0.name == "<init>" })
        #expect(constructor.descriptor == "(Ljava/lang/String;)V")
        #expect(constructor.parameters == [.reference("java/lang/String", nullable: true)])
        #expect(!constructor.isStatic)
        let path = "<kswiftk-jvm>/platform/java/io/IOException.kt"
        let file = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.path(of: $0) == path })
        #expect(index.sourceClasses[file]?.name == "java/io/IOException")
        #expect(ctx.jvmJDKPlatformDeclarationFiles.contains(file))

        let consumer = makeContextFromSource("fun noop() {}", emit: .jvmJar, includeStdlib: false)
        let consumerIndex = JVMClasspathIndex()
        try consumerIndex.injectJDKPlatformDeclarations(into: consumer)
        #expect(consumerIndex.classes["java/io/IOException"] == nil)
        #expect(!consumer.sourceManager.containsFile(path: path))
    }
}

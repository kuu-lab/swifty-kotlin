@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KClassInvariantReceiverTests {
    @Test func javaPropertyDoesNotReplaceDeclaredFunctionCalls() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KClass
        class Model
        fun KClass<Model>.java(): String = "extension"
        fun literal(): String = Model::class.java()
        fun typed(type: KClass<Model>): String = type.java()
        fun safe(type: KClass<Model>?): String? = type?.java()
        fun property(type: KClass<Model>): java.lang.Class<Model> = type.java
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(0)))
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["sample", "java"].map(ctx.interner.intern)))
        let calls = sema.bindings.callBindings.filter { expression, binding in
            ast.arena.exprRange(expression)?.start.file == file && binding.chosenCallee == extensionSymbol
        }
        #expect(calls.count == 3)
    }

    @Test func javaClassPropertyDoesNotReplaceDeclaredFunctionCalls() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KClass
        class Model
        fun KClass<Model>.javaClass(): String = "extension"
        fun literal(): String = Model::class.javaClass()
        fun typed(type: KClass<Model>): String = type.javaClass()
        fun safe(type: KClass<Model>?): String? = type?.javaClass()
        fun property(type: KClass<Model>): java.lang.Class<KClass<Model>> = type.javaClass
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(0)))
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["sample", "javaClass"].map(ctx.interner.intern)))
        let calls = sema.bindings.callBindings.filter { expression, binding in
            ast.arena.exprRange(expression)?.start.file == file && binding.chosenCallee == extensionSymbol
        }
        #expect(calls.count == 3)
    }

    @Test func javaPropertyUsesTheApplicableExtensionGetter() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KClass
        class Model
        val KClass<Model>.java: String get() = "user property"
        fun literal(): String = Model::class.java
        fun typed(type: KClass<Model>): String = type.java
        fun safe(type: KClass<Model>?): String? = type?.java
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(0)))
        let property = try #require(sema.symbols.lookup(fqName: ["sample", "java"].map(ctx.interner.intern)))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let calls = sema.bindings.callBindings.filter { expression, binding in
            ast.arena.exprRange(expression)?.start.file == file && binding.chosenCallee == getter
        }
        #expect(calls.count == 3)
    }

    @Test func javaClassPropertyResolvesThroughTheDeclaredGetter() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Model
        fun literal(): java.lang.Class<KClass<Model>> = Model::class.javaClass
        fun typed(type: KClass<Model>): java.lang.Class<KClass<Model>> = type.javaClass
        fun safe(type: KClass<Model>?): java.lang.Class<KClass<Model>>? = type?.javaClass
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(0)))
        let property = try #require(sema.symbols.lookup(fqName: ["kotlin", "jvm", "javaClass"].map(ctx.interner.intern)))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let calls = sema.bindings.callBindings.filter { expression, binding in
            ast.arena.exprRange(expression)?.start.file == file && binding.chosenCallee == getter
        }
        #expect(calls.count == 3)
    }

    private static let arguments = ["Int", "Any", "out Any", "in Int", "*"]
    // Kotlin/JVM 2.3.10: row = actual argument, column = required argument.
    private static let accepted = [
        [true, false, true, true, true],
        [false, true, true, true, true],
        [false, false, true, false, true],
        [false, false, true, true, true],
        [false, false, true, false, true],
    ]

    private func makeKClassContext(_ source: String) -> CompilationContext {
        makeContextFromSource(source, includeStdlib: false, allowDefaultStdlibLibrary: false)
    }

    @Test func exactStarReceiverReproducerIsRejected() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun KClass<Any>.fixed(): Int = 7
        fun wrong(k: KClass<*>): Int = k.fixed()
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024"].contains($0.code)
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: 0..<5, 0..<5)
    func assignmentAndFixedReceiverMatrix(actual: Int, required: Int) throws {
        let from = Self.arguments[actual]
        let to = Self.arguments[required]
        for body in [
            "fun probe(k: KClass<\(from)>): KClass<\(to)> = k",
            "fun KClass<\(to)>.fixed(): Int = 7\nfun probe(k: KClass<\(from)>): Int = k.fixed()",
        ] {
            let ctx = makeKClassContext("import kotlin.reflect.KClass\n" + body)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError == Self.accepted[actual][required],
                    "\(body): \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: ["Int", "Any", "out Any"])
    func inferredReadOnlyGenericReceiverIsAccepted(argument: String) throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.read(): Int = 7
        fun probe(k: KClass<\(argument)>): Int = k.read()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: Self.arguments)
    func explicitGenericArgumentDoesNotEraseProjection(argument: String) throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.read(): Int = 7
        fun probe(k: KClass<\(argument)>): Int = k.read<Any>()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError == (argument == "Any"), "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["Int", "Any", "out Any", "*"])
    func genericReceiverCannotConsumeCapturedProjection(argument: String) throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.consume(value: T): Int = 7
        fun probe(k: KClass<\(argument)>): Int = k.consume(42)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError == ["Int", "Any"].contains(argument),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test func localOutProjectionCannotBecomeInvariantReceiver() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun KClass<Any>.fixed(): Int = 7
        fun probe(): Int {
            val k: KClass<out Any> = Int::class
            return k.fixed()
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func localOutProjectionRemainsAssignable() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun probe(): KClass<out Any> {
            val k: KClass<out Any> = Int::class
            return k
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func boundClassReferenceRetainsOutProjection(projected: Bool) throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun KClass<\(projected ? "out Int" : "Int")>.fixed(): Int = 7
        fun probe(): Int = 42::class.fixed()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError == projected, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func boundClassReferenceStillUsesDynamicLookupAndEvaluatesReceiverOnce() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        class Item
        fun makeItem(): Item = Item()
        fun probe(): KClass<out Item> = makeItem()::class
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        #expect(kirCalls(to: .kClassOf, in: body, interner: ctx.interner).count == 1)
        let factory = try findKIRFunction(named: "makeItem", in: module, interner: ctx.interner)
        #expect(kirCalls(to: factory.symbol, in: body).count == 1)
    }

    @Test
    func exportedReceiverProjectionsSurviveMetadataImport() throws {
        let declarations = Self.arguments.enumerated().map { index, argument in
            "fun KClass<\(argument)>.fixed\(index)(): Int = 7"
        }.joined(separator: "\n")
        let producer = makeKClassContext("package fixture\nimport kotlin.reflect.KClass\n" + declarations)
        try runSema(producer)
        #expect(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "KClassReceivers",
            interner: producer.interner, functionLinkNames: [:]
        ).filter {
            $0.fqName == "fixture" || $0.fqName.hasPrefix("fixture.")
                || $0.fqName == "kotlin.reflect.KClass"
        }
        #expect(records.filter { $0.kind == .function && $0.fqName.hasPrefix("fixture.") }.count == 5)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try """
        {"formatVersion":2, "sourceVarargStorageABI": "array-v1","moduleName":"KClassReceivers","metadata":"metadata.bin"}
        """.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let metadata = encoder.serializeCompactIndexed(records)
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        try withTemporaryFile(contents: "fun main() {}") { path in
            let consumer = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(consumer)
            #expect(!consumer.diagnostics.hasError, "\(consumer.diagnostics.diagnostics)")
            let imported = try #require(consumer.sema)
            let receivers = try (0..<5).map { index in
                let symbol = try #require(imported.symbols.lookup(
                    fqName: ["fixture", "fixed\(index)"].map(consumer.interner.intern)
                ))
                return try #require(imported.symbols.functionSignature(for: symbol)?.receiverType)
            }
            for actual in 0..<5 {
                for required in 0..<5 {
                    #expect(imported.types.isSubtype(receivers[actual], receivers[required])
                            == Self.accepted[actual][required], "Imported receiver \(actual) -> \(required)")
                }
            }
        }
        try withTemporaryFile(contents: """
        import kotlin.reflect.KClass
        import fixture.fixed1
        fun wrong(k: KClass<*>): Int = k.fixed1()
        """) { path in
            let consumer = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(consumer)
            #expect(consumer.diagnostics.diagnostics.contains {
                $0.severity == .error && ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024"].contains($0.code)
            }, "\(consumer.diagnostics.diagnostics)")
        }
    }

    @Test func invariantGenericInferenceCannotWidenArgument() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.consume(value: T): Int = 7
        fun probe(k: KClass<Int>): Int = k.consume("wrong")
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func joiningClassLiteralsCannotManufactureInvariantAny() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun KClass<Any>.fixed(): Int = 7
        fun probe(flag: Boolean): Int = (if (flag) Int::class else String::class).fixed()
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func joiningProjectedReceiverAndLiteralRetainsKClass() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun probe(flag: Boolean, k: KClass<out Int>): KClass<*> {
            val joined = if (flag) k else String::class
            return joined
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func joiningCompatibleInReceiverRetainsLowerBound() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun probe(flag: Boolean, k: KClass<in Int>): KClass<in Int> {
            val joined = if (flag) k else Any::class
            return joined
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func outReceiverPreservesCovariantGenericResult() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        class Producer<out T>
        fun <T : Any> KClass<T>.read(): Producer<T> = Producer<T>()
        fun probe(k: KClass<out Any>): Producer<Any> = k.read()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func outCaptureCannotWidenInvariantGenericResult() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        class Box<T>
        fun <T : Any> KClass<T>.boxed(): Box<T>? = null
        fun wrong(k: KClass<out Any>): Box<Any>? = k.boxed()
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func outCaptureCannotConsumeThroughDependentBound() throws {
        let ctx = makeKClassContext("""
        import kotlin.reflect.KClass
        fun <T : Any, U : T> KClass<T>.consume(value: U): Int = 7
        fun wrong(k: KClass<out Any>): Int = k.consume(42)
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct KClassIsInstanceTests {
    @Test func classHandlesAndUserExtensionsUseTheirDeclaredArgumentMappings() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.reflect.KClass
        fun KClass<*>.isInstance(marker: String, count: Int): String = marker
        fun literal(): Boolean = Int::class.isInstance(value = 42)
        fun typed(k: KClass<*>): Boolean = k.isInstance(value = null)
        fun safe(k: KClass<*>?): Boolean? = k?.isInstance(value = 42)
        fun extensionCall(): String = Int::class.isInstance(count = 2, marker = "user")
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let member = ["kotlin", "reflect", "KClass", "isInstance"].map(ctx.interner.intern)
        let user = ["sample", "isInstance"].map(ctx.interner.intern)
        let ast = try #require(ctx.ast)
        let bindings = sema.bindings.callBindings.filter { entry in
            guard let range = ast.arena.exprRange(entry.key) else { return false }
            return ctx.sourceManager.path(of: range.start.file) == ctx.inputPath()
        }.values
        let memberCalls = bindings.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == member }
        #expect(memberCalls.count == 3)
        #expect(memberCalls.allSatisfy { $0.parameterMapping == [0: 0] })
        let extensionCalls = bindings.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == user }
        #expect(extensionCalls.count == 1)
        let extensionCall = try #require(extensionCalls.first)
        #expect(extensionCall.parameterMapping == [0: 1, 1: 0])
    }

    @Test func starReceiverIssue1988() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun main() {
            val k: KClass<*> = Int::class
            println(k.isInstance(42))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func projectedAndTypedReceiverContracts() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        import kotlin.reflect.cast
        import kotlin.reflect.safeCast
        fun star(k: KClass<*>): Boolean = k.isInstance(42)
        fun typed(k: KClass<Int>): Boolean = k.isInstance(null)
        fun projected(k: KClass<out Number>): Boolean = k.isInstance("other")
        fun contravariant(k: KClass<in Int>): Boolean = k.isInstance(42)
        fun castStar(k: KClass<*>): Any = k.cast(42)
        fun safeCastStar(k: KClass<*>): Any? = k.safeCast(null)
        fun castTyped(k: KClass<Int>): Int = k.cast(42)
        fun safeCastTyped(k: KClass<Int>): Int? = k.safeCast("other")
        fun castContravariant(k: KClass<in Int>): Any = k.cast(42)
        fun name(k: KClass<*>): String? = k.simpleName
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func typedCastCannotReturnAnUnrelatedType() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        import kotlin.reflect.cast
        fun wrong(k: KClass<Int>): String = k.cast(42)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0469"])
    }

    @Test func starReceiverCannotConsumeTheCapturedArgument() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.consume(value: T) {}
        fun wrong(k: KClass<*>) { k.consume(42) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["*", "in Int"])
    func projectedCastCannotReturnANarrowType(projection: String) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        import kotlin.reflect.cast
        fun wrong(k: KClass<\(projection)>): Int = k.cast(42)
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" })
    }

    @Test func explicitTypeArgumentCannotReplaceAStarCapture() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.read(): T? = null
        fun wrong(k: KClass<*>): Any? = k.read<Any>()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func userExtensionCanReadAProjectedReceiver() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun <T : Any> KClass<T>.readValue(): T? = null
        fun star(k: KClass<*>): Any? = k.readValue()
        fun projected(k: KClass<in Int>): Any? = k.readValue()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func starReceiverDoesNotSatisfyANarrowerGenericBound() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun <T : Number> KClass<T>.numeric(): Boolean = true
        fun wrong(k: KClass<*>): Boolean = k.numeric()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func starReceiverCannotConsumeThroughADependentBound() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun <T : Any, U : T> KClass<T>.consumeIndirect(value: U) {}
        fun wrong(k: KClass<*>) { k.consumeIndirect(42) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func starCaptureCannotBeReified() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        inline fun <reified T : Any> KClass<T>.reifiedRead(): Boolean = true
        fun wrong(k: KClass<*>): Boolean = k.reifiedRead()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["out Number", "in Int"])
    func projectedCaptureCannotBeReified(projection: String) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        inline fun <reified T : Any> KClass<T>.reifiedRead(): Boolean = true
        fun wrong(k: KClass<\(projection)>): Boolean = k.reifiedRead()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-REIFIED", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-REIFIED" })
    }

    @Test func concreteAndReifiedForwardedArgumentsCanBeReified() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        inline fun <reified T : Any> KClass<T>.reifiedRead(): Boolean = true
        fun ok(k: KClass<Int>): Boolean = k.reifiedRead()
        inline fun <reified U : Any> fwd(k: KClass<U>): Boolean = k.reifiedRead()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func starCaptureCannotWidenAnInvariantResult() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Box<T>
        fun <T : Any> KClass<T>.boxed(): Box<T>? = null
        fun wrong(k: KClass<*>): Box<Any>? = k.boxed()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func starCaptureCannotReplaceAnOwnerTypeArgument() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Holder<T : Any> {
            fun KClass<T>.readOnly(): Boolean = true
        }
        fun Holder<Any>.wrong(k: KClass<*>): Boolean = k.readOnly()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct KClassCaptureInferenceTests {
    private static let declarations = """
    import kotlin.reflect.KClass
    class Box<T>(var value: T)
    fun <T : Any> KClass<T>.consume(value: T): Int = 7
    fun <T : Any> KClass<T>.produce(value: T): T = value
    fun <T : Any> KClass<T>.box(value: T): Box<T> = Box(value)
    fun <T : Any> KClass<T>.list(value: T): List<T> = null as List<T>
    fun <T : Any> KClass<T>.read(): T = 42 as T
    fun <T : Any> KClass<T>.same(): KClass<T> = this
    """

    @Test(arguments: [
        ("Int", "k.consume(42)", true),
        ("Any", "k.consume(42)", true),
        ("in Int", "k.consume(42)", true),
        ("out Any", "k.consume(42)", false),
        ("*", "k.consume(42)", false),
        ("Int", "k.consume(\"wrong\")", false),
        ("in Int", "k.consume(\"wrong\")", false),
        ("in Int", "k.consume(null)", false),
        ("Int", "k.consume<Int>(42)", true),
        ("Any", "k.consume<Any>(42)", true),
        ("in Int", "k.consume<Int>(42)", false),
        ("in Int", "k.consume<Any>(42)", false),
        ("out Any", "k.consume<Any>(42)", false),
        ("*", "k.consume<Any>(42)", false),
        ("in Int", "val result: Any = k.produce(42)", true),
        ("in Int", "val result: Int = k.produce(42)", false),
        ("in Int", "val result: Box<out Any> = k.box(42)", true),
        ("in Int", "val result: Box<in Int> = k.box(42)", true),
        ("in Int", "val result: Box<Int> = k.box(42)", false),
        ("in Int", "val result: Box<Any> = k.box(42)", false),
        ("in Int", "val result: List<Any> = k.list(42)", true),
        ("in Int", "val result: List<Int> = k.list(42)", false),
        ("in Int", "val result = k.box(42); result.value = 43", true),
        ("in Int", "val result = k.box(42); result.value = \"wrong\"", false),
        ("out Int", "val result: Int = k.read()", true),
        ("out Any", "val result: Any = k.read()", true),
        ("in Int", "val result: Any = k.read()", true),
        ("*", "val result: Any = k.read()", true),
        ("in Int", "val result: Int = k.read()", false),
        ("*", "val result: Int = k.read()", false),
        ("in Int", "val result: KClass<Any> = k.same()", false),
        ("in Int", "val result: KClass<Int> = k.same()", false),
        ("in Int", "val result: KClass<out Any> = k.same()", true),
        ("in Int", "val result: KClass<in Int> = k.same()", true),
        ("in Int", "val result: KClass<in String> = k.same()", false),
        ("out Int", "val result: KClass<out Int> = k.same()", true),
        ("out Int", "val result: Int = k.read() + 1", true),
        ("out Int", "val result: Int = -k.read()", true),
        ("out Boolean", "val result: Boolean = !k.read()", true),
        ("out String", "val result: String = k.read() + \"x\"", true),
        ("in Int", "k.read() + 1", false),
        ("in Int", "-k.read()", false),
        ("in Int", "val result: Int = 1 + k.read()", false),
        ("out Boolean", "-k.read()", false),
    ])
    func projectedReceiverMatrix(projection: String, statement: String, accepted: Bool) throws {
        let source = Self.declarations + "\nfun probe(k: KClass<\(projection)>) { \(statement) }"
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == !accepted, "\(source)\n\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [
        "val k = Int::class; k.consume(42)",
        "val k = kotlin.Int::class; k.consume(42)",
        "val k: KClass<Int> = Int::class; k.consume(42)",
        "val k: KClass<in Int> = Int::class; k.consume(42)",
        "val k: KClass<in Int> = Any::class; k.consume(42)",
    ])
    func classLiteralAndStoredReceivers(statement: String) throws {
        let ctx = try semaContext(from: Self.declarations + "\nfun probe() { \(statement) }", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.classRefTargetTypes.count == 1)
        let ref = try #require(sema.bindings.classRefTargetTypes.keys.first)
        #expect(!sema.bindings.boundClassRefExprs.contains(ref))
        let result = try #require(sema.bindings.exprType(for: ref))
        #expect(result != sema.types.errorType)
        if statement.hasPrefix("val k =") {
            guard case let .kClassType(kClass) = sema.types.kind(of: result) else {
                Issue.record("Expected an unbound KClass type")
                return
            }
            #expect(kClass.argument == sema.types.intType)
        }
    }

    @Test func capturedBoundsAndIdentityRemainDistinct() throws {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let first = types.makeCapturedType(parameter: parameter, lower: types.intType, upper: types.anyType)
        let second = types.makeCapturedType(parameter: parameter, lower: types.intType, upper: types.anyType)
        #expect(types.isSubtype(types.intType, first))
        #expect(!types.isSubtype(types.stringType, first))
        #expect(types.isSubtype(first, types.anyType))
        #expect(!types.isSubtype(first, types.intType))
        #expect(!types.isSubtype(first, second))
        #expect(types.isSubtype(first, types.makeNullable(first)))
        let mapping = types.makeTypeVarBySymbol([parameter])
        let variable = try #require(mapping[parameter])
        #expect(types.substituteTypeParameters(in: first, substitution: [variable: types.intType], typeVarBySymbol: mapping) == first)
    }

    @Test func capturedUpperBoundSupportsGenericMembers() throws {
        let source = Self.declarations + """
        \nclass Foo<U>(val value: U) { fun get(): U = value }
        fun probe(k: KClass<out Foo<String>>) {
            val result = k.read()
            val property: String = result.value
            val method: String = result.get()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func metadataApproximationPreservesWritableAndNullableBounds() throws {
        let types = TypeSystem()
        let captured = types.makeCapturedType(parameter: SymbolID(rawValue: 1), lower: types.intType, upper: types.anyType)
        let boxSymbol = SymbolID(rawValue: 2)
        let sink = types.make(.classType(ClassType(classSymbol: boxSymbol, args: [.in(captured)])))
        let expectedSink = types.make(.classType(ClassType(classSymbol: boxSymbol, args: [.in(types.intType)])))
        #expect(types.approximatingCapturedTypes(in: sink) == expectedSink)
        let out = types.makeCapturedType(parameter: SymbolID(rawValue: 1), lower: types.nothingType, upper: types.intType)
        let nullable = types.makeNullable(out)
        let box = types.make(.classType(ClassType(classSymbol: boxSymbol, args: [.invariant(nullable)])))
        let approximated = types.approximatingCapturedTypes(in: box)
        let acceptsNull = types.make(.classType(ClassType(classSymbol: boxSymbol, args: [.out(types.makeNullable(types.intType))])))
        let nonNull = types.make(.classType(ClassType(classSymbol: boxSymbol, args: [.out(types.intType)])))
        #expect(types.isSubtype(approximated, acceptsNull))
        #expect(!types.isSubtype(approximated, nonNull))
    }

    @Test func capturedUpperBoundsSupportBuiltinOperators() throws {
        let source = Self.declarations + """
        \nfun add(k: KClass<out Int>): Int = k.read() + 1
        fun neg(k: KClass<out Int>): Int = -k.read()
        fun cmp(k: KClass<out Int>): Boolean = k.read() < 100
        fun str(k: KClass<out String>): String = k.read() + "x"
        fun bool(k: KClass<out Boolean>): Boolean = !k.read()
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct KClassConstructorBootstrapTests {
    @Test(arguments: ["*", "in Box", "out Any"])
    func projectedConstructorsCannotReturnNarrowerType(projection: String) throws {
        _ = try semaContext(from: """
        import kotlin.reflect.KClass
        import kotlin.reflect.KFunction
        class Box
        fun wrong(k: KClass<\(projection)>): Collection<KFunction<Box>> = k.constructors
        fun KClass<\(projection)>.implicit(): Collection<KFunction<Box>> = constructors
        """, expecting: [.error("KSWIFTK-SEMA-0469", count: 2)], includeStdlib: false)
    }

    @Test func bootstrapPropertyUsesOrdinaryGenericMemberLookup() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KCallable
        import kotlin.reflect.KFunction
        fun same(fn: KFunction<String>): KCallable<String> = fn
        fun widen(fn: KFunction<String>): KCallable<Any> = fn
        fun readName(fn: KFunction<String>): String = fn.name
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let classFQName = ["kotlin", "reflect", "KClass"].map(interner.intern)
        let kClass = try #require(sema.symbols.lookupNominal(fqName: classFQName))
        let kFunction = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "reflect", "KFunction"].map(interner.intern)
        ))
        let kCallable = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "reflect", "KCallable"].map(interner.intern)
        ))
        #expect(sema.types.nominalTypeParameterSymbols(for: kCallable).count == 1)
        #expect(sema.types.nominalTypeParameterVariances(for: kCallable) == [.out])
        let name = interner.intern("constructors")
        let property = try #require(sema.symbols.lookup(fqName: classFQName + [name]))
        #expect(sema.symbols.symbol(property)?.kind == .property)
        #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == true)
        #expect(sema.types.nominalTypeParameterVariances(for: kClass) == [.invariant])
        #expect(sema.types.nominalTypeParameterVariances(for: kFunction) == [.out])
        let receiver = sema.types.make(.classType(ClassType(
            classSymbol: kClass, args: [.invariant(sema.types.stringType)]
        )))
        let found = try #require(TypeCheckHelpers().lookupMemberProperty(
            named: name, receiverType: receiver, sema: sema
        ))
        #expect(found.symbol == property)
        guard case let .classType(collection) = sema.types.kind(of: found.type),
              case let .invariant(element)? = collection.args.first,
              case let .classType(function) = sema.types.kind(of: element)
        else { Issue.record("Expected Collection<KFunction<String>>"); return }
        #expect(function.classSymbol == kFunction)
        #expect(function.args == [.invariant(sema.types.stringType)])
        let callable = sema.types.make(.classType(ClassType(
            classSymbol: kCallable, args: [.invariant(sema.types.stringType)]
        )))
        let widerFunction = sema.types.make(.classType(ClassType(
            classSymbol: kFunction, args: [.invariant(sema.types.anyType)]
        )))
        #expect(sema.types.isSubtype(element, callable))
        #expect(!sema.types.isSubtype(widerFunction, callable))
        #expect(!sema.types.isSubtype(receiver, callable))
    }

    @Test func bundledPropertyIsNotDuplicatedByTheBootstrapRegistration() throws {
        let ctx = try semaContext(from: "fun sample() {}", includeStdlib: true)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KClass", "constructors"].map(ctx.interner.intern)
        let properties = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.symbol($0)?.kind == .property
        }
        let property = try #require(properties.first)
        #expect(properties.count == 1)
        #expect(sema.symbols.isSourceBackedSymbol(property))
    }
}

@Suite
struct KClassSingletonPropertyTests {
    @Test func legacyPropertiesCannotBeInvokedWithoutAnExtension() throws {
        let ctx = try semaContext(from: """
        class Model
        fun invalid(): Any? = Model::class.properties()
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test(arguments: ["Model::class.properties", "klass.properties", "nullable?.properties"])
    func undeclaredReflectionPropertiesAreUnresolved(expression: String) throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        class Model
        fun invalid(klass: KClass<*>, nullable: KClass<*>?): Any? = \(expression)
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("properties")
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func constructorMetadataPropertyIsNotAFunction() throws {
        let ctx = try semaContext(from: """
        class Box
        fun invalid(): Any? = Box::class.constructors()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test func typedSingletonAndSealedSubclassProperties() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        object Obj { val value = 42 }
        sealed class Root
        class Child : Root()
        sealed interface SealedIface
        fun <T : Any> instance(k: KClass<T>): T? = k.objectInstance
        fun singleton(): Obj? = Obj::class.objectInstance
        fun subclasses(): List<KClass<out Root>> = Root::class.sealedSubclasses
        fun projected(k: KClass<in Obj>): Any? = k.objectInstance
        fun erased(k: KClass<*>): Any? = k.objectInstance
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ABSTRACT" })
    }

    @Test func contravariantSingletonCannotBeReadAsNarrowType() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KClass
        fun wrong(k: KClass<in String>): String? = k.objectInstance
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
    }

    @Test func typeOfBootstrapUsesNormalTypeArgumentChecking() throws {
        let ctx = try semaContext(from: """
        import kotlin.reflect.KType
        import kotlin.reflect.typeOf
        import kotlin.reflect.typeOf as reflected
        inline fun <reified T : CharSequence> bounded(): KType = reflected<T>()
        fun direct(): KType = typeOf<String?>()
        fun qualified(): KType = kotlin.reflect.typeOf<String>()
        fun missing() = typeOf()
        fun excess() = typeOf<String, Int>()
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-INFER", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 2)
        let sema = try #require(ctx.sema)
        let calls = sema.bindings.callBindings.values.filter {
            sema.wellKnownSymbols.reflectIntrinsic(for: $0.chosenCallee) == .typeOf
        }
        #expect(calls.count == 3)
        #expect(calls.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test func userTypeOfStillShadowsTheStdlibIntrinsic() throws {
        let ctx = try kirContext(from: """
        fun <T> typeOf(): Int = 7
        fun main() { println(typeOf<Int>()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("typeOf"))
        #expect(!callees.contains(runtimeABIName(.typeOf)))
    }
}

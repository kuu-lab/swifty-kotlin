#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LLVMOptimizationRegressionTests {
    @Test
    func localeRuntimeTypeIdentitySurvivesErasure() throws {
        let source = try diffCaseSource("locale_runtime_type_identity.kt")
        let target = TargetTriple.hostDefault()
        let artifactBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("locale-type-stdlib-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: artifactBase + ".kklib") }
        let artifactPath = try StdlibArtifactBuilder.build(outputBase: artifactBase, target: target)
        for optimization in [OptimizationLevel.O0, .O2] {
            for stdlibFromSource in [false, true] {
                try assertOutput(
                    source,
                    moduleName: "LocaleRuntimeTypeIdentity",
                    expected: """
                    true
                    true
                    true
                    true
                    true
                    false
                    true
                    false
                    true
                    true
                    true
                    true
                    true
                    true
                    true
                    en_US
                    bad cast
                    true
                    true
                    false
                    false
                    2
                    true
                    false
                    """ + "\n",
                    optimization: optimization,
                    stdlibPath: stdlibFromSource ? nil : artifactPath,
                    stdlibFromSource: stdlibFromSource,
                    target: target
                )
            }
        }
    }

    @Test
    func measureTimeDurationKeepsValidBlocksAndPropagatesExceptions() throws {
        let source = try diffCaseSource("measure_time_duration.kt")
        let target = TargetTriple.hostDefault()
        let artifactBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("measure-time-stdlib-\(UUID().uuidString)").path
        defer { try? FileManager.default.removeItem(atPath: artifactBase + ".kklib") }
        let artifactPath = try StdlibArtifactBuilder.build(outputBase: artifactBase, target: target)
        for optimization in [OptimizationLevel.O0, .O2] {
            for stdlibFromSource in [false, true] {
                try assertOutput(
                    source,
                    moduleName: "MeasureTimeDurationBlocks",
                    expected: "true\ntrue\ntest error\n",
                    optimization: optimization,
                    stdlibPath: stdlibFromSource ? nil : artifactPath,
                    stdlibFromSource: stdlibFromSource,
                    target: target
                )
            }
        }
    }

    @Test(arguments: [0, 1, 2, 3])
    func integerPrintlnEmitsObjectAtEachOptimizationLevel(optimization: Int) throws {
        try withTemporaryFile(contents: "fun main() { println(1+1) }\n") { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("integer-println-\(UUID().uuidString).o").path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let context = CompilationContext(
                options: CompilerOptions(
                    moduleName: "IntegerPrintlnObject", inputs: [path], outputPath: outputPath,
                    emit: .object, target: TargetTriple.hostDefault(),
                    optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try runToKIR(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            #expect(!context.diagnostics.hasError)
            let generatedPath = try #require(context.generatedObjectPath)
            #expect(!(try Data(contentsOf: URL(fileURLWithPath: generatedPath))).isEmpty)
        }
    }

    @Test(arguments: [true, false])
    func optimizedLocaleToStringUsesTheFlatRuntimeABI(stdlibFromSource: Bool) throws {
        try assertOutput(
            """
            import java.util.Locale
            fun main() {
                println(1+1)
                println(Locale("en", "US").toString())
            }
            """,
            moduleName: "OptimizedLocaleToString", expected: "2\nen_US\n",
            optimization: .O2, stdlibFromSource: stdlibFromSource
        )
    }

    @Test(arguments: [0, 2])
    func annotatedSecondaryConstructorsKeepTheirDelegation(optimization: Int) throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/annotated_constructor_delegation.kt"), encoding: .utf8)
        try assertOutput(source, moduleName: "AnnotatedConstructorDelegation", expected: "7\n2\n9\n",
                         optimization: try #require(OptimizationLevel(rawValue: optimization)))
    }

    @Test(arguments: [0, 2])
    func sourceInjectedHelloUsesCoroutineMarkerABI(optimization: Int) throws {
        try assertOutput(
            "fun main() { println(\"hello\") }",
            moduleName: "SourceInjectedHelloCoroutineABI",
            expected: "hello\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibFromSource: true
        )
    }

    @Test
    func topLevelPropertyIncrementCompilesWithSourceStdlibAtO2() throws {
        let source = """
        public var inc: Int = 0

        public var propInc: Int = 0
            get() { inc++; return field }
            set(a: Int) {
                inc++
                field = a
            }

        public var dec: Int = 0

        public var propDec: Int = 0
            get() { dec--; return field }
            set(a: Int) {
                dec--
                field = a
            }

        fun box(): String {
            propInc++
            if (inc != 2) return "fail in postfix increment: ${inc} != 2"
            if (propInc != 1) return "fail in postfix increment: ${propInc} != 1"

            propDec--
            if (dec != -2) return "fail in postfix decrement: ${dec} != -2"
            if (propDec != -1) return "fail in postfix decrement: ${propDec} != -1"

            return "OK"
        }
        fun main() { println(box()) }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent("kt4152-source-o2-\(UUID().uuidString)").path
            let objectPath = outputBase + ".o"
            defer { try? FileManager.default.removeItem(atPath: objectPath) }

            let options = CompilerOptions(
                moduleName: "Kt4152SourceStdlibO2",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .object,
                target: TargetTriple.hostDefault(),
                optLevel: .O2,
                allowDefaultStdlibLibrary: false
            )
            let result = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(result, context: "kt4152 source-stdlib O2 object compilation")
            #expect(FileManager.default.fileExists(atPath: objectPath))
        }
    }

    @Test
    func highArityFunctionInvokesAndCurryBodiesEmitValidLLVMAtO0AndO2() throws {
        let arities = [5, 6, 7, 8, 14]
        let declarations = arities.flatMap { arity -> [String] in
            let functionType = "Function\(arity)<\(Array(repeating: "Int", count: arity + 1).joined(separator: ", "))>"
            let invokeArguments = (1...arity).map(String.init).joined(separator: ", ")
            let functionParameters = (0..<arity).map { "p\($0): Int" }
            let curryArguments = (0..<arity).map { "p\($0)" }.joined(separator: ", ")
            let curryResultType = String(repeating: "(Int) -> ", count: arity) + "Int"
            let curryBody = functionParameters.reversed().reduce("fn.invoke(\(curryArguments))") { body, parameter in
                "{ \(parameter) -> \(body) }"
            }
            return [
                "fun direct\(arity)(fn: \(functionType)): Int = fn.invoke(\(invokeArguments))",
                "fun curry\(arity)(fn: \(functionType)): \(curryResultType) = \(curryBody)",
            ]
        }
        let source = declarations.joined(separator: "\n")

        try withTemporaryFile(contents: source) { inputPath in
            for optimization in [OptimizationLevel.O0, .O2] {
                let outputBase = FileManager.default.temporaryDirectory
                    .appendingPathComponent("function-invoke-arity-\(UUID().uuidString)").path
                let objectPath = outputBase + ".o"
                defer { try? FileManager.default.removeItem(atPath: objectPath) }
                let options = CompilerOptions(
                    moduleName: "FunctionInvokeArity",
                    inputs: [inputPath],
                    outputPath: outputBase,
                    emit: .object,
                    target: TargetTriple.hostDefault(),
                    optLevel: optimization,
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                )
                let result = makeTestDriver().runForTesting(options: options)
                try assertCompilationSucceeded(result, context: "Function invocation object compilation at \(optimization)")
                #expect(FileManager.default.fileExists(atPath: objectPath))
            }
        }
    }

    @Test
    func kuu2402SourceAndArtifactO2PreserveGenericUnitLambdaResult() throws {
        let arityChecks = (0...22).map { arity -> (declaration: String, call: String, expected: String) in
            let parameterNames = (0..<arity).map { "p\($0 + 1)" }
            let typeArguments = Array(repeating: "Int", count: arity + 1).joined(separator: ", ")
            let functionType = "Function\(arity)<\(typeArguments)>"
            let values = (0..<arity).map { $0 + 1 }
            let invokeArguments = values.map(String.init).joined(separator: ", ")
            let invokeBody = arity == 0 ? "fn.invoke()" : "fn.invoke(\(invokeArguments))"
            let declaration = "fun invoke\(arity)(fn: \(functionType)): Int = \(invokeBody)"
            let lambdaBody = parameterNames.isEmpty ? "0" : parameterNames.joined(separator: " + ")
            let lambda = parameterNames.isEmpty
                ? "{ \(lambdaBody) }"
                : "{ \(parameterNames.joined(separator: ", ")) -> \(lambdaBody) }"
            let call = "println(invoke\(arity) \(lambda))"
            let expected = String(values.reduce(0, +))
            return (declaration, call, expected)
        }
        let source = """
        var result = ""

        fun <K> materialize(): K {
            result += "K"
            return "str" as K
        }

        fun consume(block: () -> Unit) {
            block()
        }

        \(arityChecks.map(\.declaration).joined(separator: "\n"))

        fun main() {
            consume { materialize<String>() }
            print(result)
            println()
            \(arityChecks.map(\.call).joined(separator: "\n"))
        }
        """
        let expected = "K\n" + arityChecks.map(\.expected).joined(separator: "\n") + "\n"

        for stdlibFromSource in [true, false] {
            try assertOutput(
                source,
                moduleName: stdlibFromSource ? "KUU2402SourceStdlibO2" : "KUU2402ArtifactStdlibO2",
                expected: expected,
                optimization: .O2,
                stdlibFromSource: stdlibFromSource
            )
        }
    }

    @Test(arguments: [0, 2])
    func sourceInjectedCompanionDurationGettersUseDispatchReceiver(optimization: Int) throws {
        try assertOutput(
            """
            import kotlin.time.Duration.Companion.nanoseconds
            import kotlin.time.Duration.Companion.microseconds
            fun main() {
                println(7.nanoseconds.inWholeNanoseconds)
                println(5L.microseconds.inWholeMicroseconds)
                println(1.5.microseconds.inWholeNanoseconds)
            }
            """,
            moduleName: "SourceInjectedCompanionDurationABI",
            expected: "7\n5\n1500\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibFromSource: true
        )
    }

    @Test(arguments: [0, 2])
    func replaceFirstCharImportedBuilderAddressesUseDeclaredABI(optimization: Int) throws {
        let source = """
        fun main() {
            println("hello".replaceFirstChar { it.uppercase() })
            println("aBc".replaceFirstChar { it.lowercase() })
            println("hello".replaceFirstChar { it.uppercaseChar() })
            println("aBc".replaceFirstChar { it.lowercaseChar() })
            println("ßeta".replaceFirstChar { it.uppercase() })
            println("hello".replaceFirstChar(Char::titlecase))
            val titlecase: (Char) -> String = Char::titlecase
            println("ßeta".replaceFirstChar(titlecase))
            println("x".replaceFirstChar { "YY" })
            val replacement: CharSequence = "ZZ"
            println("hello".replaceFirstChar { replacement })
            val stringReplacement = "SS"
            println("hello".replaceFirstChar { stringReplacement })
            println("hello".replaceFirstChar { "" })
            var calls = 0
            println("".replaceFirstChar { calls++; it.uppercase() })
            println("".replaceFirstChar { calls++; it.uppercaseChar() })
            println(calls)
            try {
                "hello".replaceFirstChar {
                    if (it == 'h') throw IllegalArgumentException("transform")
                    it.uppercase()
                }
            } catch (e: IllegalArgumentException) {
                println(e.message)
            }
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationReplaceFirstChar",
            expected: "Hello\naBc\nHello\naBc\nSSeta\nHello\nSseta\nYY\nZZello\nSSello\nello\n\n\n0\ntransform\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func arrayListMemberBridgesUseRuntimeThrowingABI(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_989_arraylist_member_bridge.kt"
        ), encoding: .utf8)
        try assertOutput(
            source,
            moduleName: "ArrayListMemberBridgeABI",
            expected: "[1]\n[1]\nfalse\ntrue\n[]\nout of bounds\n2\n[2]\ntrue\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func sourceInjectedStdlibRuntimeBridges(optimization: Int) throws {
        let source = """
        enum class Entry { FIRST, SECOND }

        fun main() {
            println("hello")
            println(Pair(1, 2).first)
            println(Triple(1, 2, 3).third)
            println(UnsupportedOperationException("unsupported").message)
            println(IllegalStateException("illegal").message)
            println(enumValues<Entry>().size)
            println(Regex("ab").find("abc")!!.value)
            println(listOf(1, 2, 3).windowed(2) { it.sum() })
            val offset = 10
            println(listOf(1, 2, 3).windowed(2) { it.sum() + offset })
            println("12".toIntOrNull())
            println("invalid".toIntOrNull())
            println(kotlin.system.System.nanoTime() > 0)
            println(kotlin.native.Platform.getAvailableProcessors() > 0)
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMSourceInjectedRuntimeBridges",
            expected: "hello\n1\n3\nunsupported\nillegal\n2\nab\n[3, 5]\n[13, 15]\n12\nnull\ntrue\ntrue\n",
            optimization: optimization == 0 ? .O0 : .O2,
            stdlibFromSource: true
        )
    }

    @Test(arguments: [0, 2])
    func inheritedMapToStringUsesImportedABI(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_1157_abstract_mutable_map_putall.kt"
        ), encoding: .utf8)
        try assertOutput(
            source,
            moduleName: "InheritedMapToStringABI",
            expected: "9\n{initial=1, new=4, source=9}\n{initial=1, new=4, source=9}\n{source=9}\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test
    func optimizedStdlibArtifactRetainsExternallyCalledEntryPoints() throws {
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("llvm-optimization-stdlib-\(UUID().uuidString)")
            .path
        defer { try? FileManager.default.removeItem(atPath: outputBase + ".kklib") }

        let options = CompilerOptions(
            moduleName: "KSwiftKStdlib",
            inputs: [],
            outputPath: outputBase,
            emit: .library,
            target: defaultTargetTriple(),
            optLevel: .O2,
            stdlibOnly: true,
            allowDefaultStdlibLibrary: false
        )
        let context = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)

        let source = """
        enum class Status(val code: Int) {
            OK(200),
            NOT_FOUND(404)
        }

        class Outer {
            class Inner {
                fun value(): Int = 7
            }
        }

        fun main() {
            println(Status.OK.code)
            println(Status.NOT_FOUND.code)
            println(Outer.Inner().value())
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationStdlibConsumer",
            expected: "200\n404\n7\n",
            optimization: .O2,
            stdlibPath: outputBase + ".kklib"
        )
    }

    @Test(arguments: [0, 2])
    func enumConstructorDelegationRemainsValidAtEachOptimizationLevel(optimization: Int) throws {
        let source = """
        enum class Status(val code: Int) {
            OK(200),
            NOT_FOUND(404)
        }

        fun main() {
            println(Status.OK.code)
            println(Status.NOT_FOUND.code)
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationEnumConstructor",
            expected: "200\n404\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func nestedConstructorIsEmittedExactlyOnceAtEachOptimizationLevel(optimization: Int) throws {
        let source = """
        class Outer {
            class Inner {
                fun value(): Int = 7
            }
        }

        fun main() {
            println(Outer.Inner().value())
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationNestedConstructor",
            expected: "7\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func nestedClassRuntimeSemanticsRemainValidAtEachOptimizationLevel(optimization: Int) throws {
        let source = try diffCaseSource("kuu_593_nested_class_runtime.kt")
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationNestedClassRuntime",
            expected: "true\ntrue\nfalse\ntrue\ntrue\nA5\n10\nA(n=5)\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func nestedConstructorPropertiesDoNotPanicAtEachOptimizationLevel(optimization: Int) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_994_nested_constructor_properties.kt"
        ), encoding: .utf8)
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationNestedConstructorProperties",
            expected: "a\nb 1\n2\n3\n9\n3\n6\n9\ncircle=5\nrect=21\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func virtualPropertyGetterArityDoesNotCollideWithSameNamedMethodAtEachOptimizationLevel(optimization: Int) throws {
        let source = try diffCaseSource("llvm_virtual_property_getter_arity.kt")
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationVirtualGetterArity",
            expected: "30\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func stringVarargConstructorUsesPackedListABIAtEachOptimizationLevel(optimization: Int) throws {
        let source = """
        class TextBundle(vararg values: String) {
            val count: Int = values.size
        }

        fun main() {
            println(TextBundle("a", "b", "c").count)
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationStringVarargConstructor",
            expected: "3\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func reflectedStringVarargsRetainArrayABI(optimization: Int) throws {
        try assertOutput(
            try diffCaseSource("annotation_vararg_reflection.kt"),
            moduleName: "ReflectedStringVarargABI",
            expected: "label\n2\nb\n3\n5\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func boxedChannelCloseCallbackExpandsItsNamedABIPair(optimization: Int) throws {
        try assertOutput(
            try diffCaseSource("channel_boxed_close_callback.kt"),
            moduleName: "BoxedChannelCloseCallbackABI",
            expected: "true\ntrue\n1\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [0, 2])
    func branchingSuspendStateMachineRemainsValidAtEachOptimizationLevel(optimization: Int) throws {
        let source = """
        import kotlin.coroutines.*

        suspend fun branch(flag: Boolean): Int {
            if (flag) {
                return suspendCoroutine<Int> { cont: Continuation<Int> ->
                    cont.resume(1)
                }
            }
            return suspendCoroutine<Int> { cont: Continuation<Int> ->
                cont.resume(2)
            }
        }

        suspend fun branchTrue(): Int = branch(true)
        suspend fun branchFalse(): Int = branch(false)

        fun main() {
            println(runBlocking(branchTrue))
            println(runBlocking(branchFalse))
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationBranchingSuspend",
            expected: "1\n2\n",
            optimization: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test
    func singleAssignmentAcrossControlFlowMergeRemainsValidAtO2() throws {
        let source = try diffCaseSource("collection_firstnotnullof.kt")
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationControlFlowMerge",
            expected: "two\nmissing\n",
            optimization: .O2
        )
    }

    @Test
    func runtimeFunctionAddressDoesNotWidenDirectCallAtO2() throws {
        let source = """
        fun main() {
            val associated = ("abca" as CharSequence).associate { ch -> ch to 1 }
            println(associated.size)
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationRuntimeFunctionAddress",
            expected: "3\n",
            optimization: .O2
        )
    }

    @Test
    func channelReceiveUsesPointerOutParameterAtO2() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*

        fun main() = runBlocking {
            val channel = Channel<Int>()
            launch {
                channel.send(42)
                channel.close()
            }
            println(channel.receive())
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationChannelReceive",
            expected: "42\n",
            optimization: .O2
        )
    }

    @Test
    func bareCompanionGetterCarriesItsReceiverAtO2() throws {
        let source = """
        class C {
            companion object {
                val answer: Int get() = 42
            }

            fun readAnswer() = answer
        }

        fun main() {
            println(C().readAnswer())
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationCompanionGetter",
            expected: "42\n",
            optimization: .O2
        )
    }

    @Test
    func jvmOverloadsWrappersRouteThroughDefaultStubAtO2() throws {
        let source = """
        class Greeter {
            @JvmName("helloForJava")
            @JvmOverloads
            fun greet(prefix: String = "Hello", suffix: String = "!"): String {
                return prefix + suffix
            }
        }

        fun main() {
            val greeter = Greeter()
            println(greeter.greet())
            println(greeter.greet("Hi"))
        }
        """
        try assertOutput(
            source,
            moduleName: "LLVMOptimizationJvmOverloads",
            expected: "Hello!\nHi!\n",
            optimization: .O2
        )
    }

    private func assertOutput(
        _ source: String,
        moduleName: String,
        expected: String,
        optimization: OptimizationLevel,
        stdlibPath: String? = nil,
        stdlibFromSource: Bool = false,
        target: TargetTriple? = nil
    ) throws {
        try withTemporaryFile(contents: source) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("llvm-optimization-\(UUID().uuidString)")
                .path
            let libraryPath: String?
            if stdlibFromSource {
                libraryPath = nil
            } else if let stdlibPath {
                libraryPath = stdlibPath
            } else {
                libraryPath = try testStdlibArtifactPath()
            }
            let options = CompilerOptions(
                moduleName: moduleName,
                inputs: [path],
                outputPath: outputPath,
                emit: .executable,
                target: target ?? defaultTargetTriple(),
                optLevel: optimization,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: !stdlibFromSource
            )
            let context = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0, "Unexpected runtime failure: \(result.stderr)")
            let normalized = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
            #expect(normalized == expected)
        }
    }
}
// Opt-in LLVM witnesses share the same fixtures as their ordinary feature
// tests while always compiling them with O2, regardless of the default.
extension LLVMOptimizationRegressionTests {
    @Test
    func optimizedPrimitivePrintln() throws {
        try ConsolePrintPrimitiveLoweringTests().checkTestPrimitivePrintlnOutput(optimization: "O2")
    }

    @Test
    func optimizedEnumEntriesInitializeBeforeCompanion() throws {
        try EnumLazyInitGuardExecutionTests().checkEntriesInitializeBeforeCompanion(optimization: 2)
    }

    @Test
    func optimizedForwardEnumInitializesCompanion() throws {
        try EnumLazyInitGuardExecutionTests().checkSourceForwardStorageFreeEnumStillInitializesCompanion(optimization: 2)
    }

    @Test
    func optimizedCompanionsInitializeInInheritanceOrder() throws {
        try SupertypeCompanionInitExecutionTests().checkInitializesCompanionsInInheritanceOrderOnce(optimized: true)
    }

    @Test
    func optimizedGCFrameRootSlotsAreContiguous() throws {
        try GCShadowFrameCodegenTests().checkRootFrameSlotsAreContiguousInParameterThenExpressionOrder(optimization: 2)
    }

    @Test(arguments: [false, true])
    func optimizedGCInitializesReferenceParametersBeforeFrameRegistration(withoutTypeInformation: Bool) throws {
        try GCShadowFrameCodegenTests().checkReferenceParametersAreInitializedBeforeFrameRegistration(withoutTypeInformation: withoutTypeInformation, optimization: 2)
    }

    @Test
    func optimizedGCRootsRawStringCallbackBeforeConversion() throws {
        try GCShadowFrameCodegenTests().checkRawStringCallbackParameterIsRootedBeforeConversion(optimization: 2)
    }

    @Test
    func optimizedGCRootsWeakReadResult() throws {
        try GCShadowFrameCodegenTests().checkWeakReadPublishesItsResultIntoPreciseRoot(optimization: 2)
    }

    @Test
    func optimizedGCStoresGlobalRoots() throws {
        try GCShadowFrameCodegenTests().checkStoresStaticAndThreadLocalGlobalsAsRoots(optimization: 2)
    }

    @Test
    func optimizedGCKeepsBalancedReturnPaths() throws {
        try GCShadowFrameCodegenTests().checkEmitsRootsAndBalancedReturnPaths(optimization: 2)
    }

    @Test
    func optimizedGCKeepsSafepointsAndClearsDeadRoots() throws {
        try GCShadowFrameCodegenTests().checkEmitsMutatorSafepointsAndClearsDeadTemporaryRoots(optimization: 2)
    }

    @Test
    func optimizedFutureUsesCallbackRuntimeABI() throws {
        try FutureInvokeCallbackABITests().checkCallbacksUseRuntimeABI(optimization: 2)
    }

    @Test
    func optimizedKlibUnwindsAndRunsFinally() throws {
        try KlibTryCatchFinallyExecutionTests().checkExecutesSerializedTryCatchFinally(optimization: 2)
    }

    @Test
    func optimizedInlineNonLocalReturnUnpinsThroughLibrary() throws {
        try CodegenBackendUsePinnedNonLocalReturnTests().checkReturnsAndCleanupAcrossCompilationRoutes(route: "producer", optimization: 2)
    }

    @Test
    func optimizedArtifactPreservesFrozenCollectionAliases() throws {
        try CodegenBackendFrozenListAliasTests().checkFrozenAliases(useArtifact: true, level: .O2)
    }

    @Test
    func branchAndThrowMergesVerifyAndRunAtO0AndO2() throws {
        let source = """
        fun risky(value: Int): Int {
            if (value < 0) throw IllegalArgumentException("negative")
            return value + 10
        }

        fun choose(flag: Boolean, value: Int): Int {
            var result = -1
            try {
                if (flag) {
                    result = risky(value)
                } else {
                    result = risky(value + 1)
                }
            } catch (error: IllegalArgumentException) {
                result = if (flag) 17 else 29
            }
            return result + 1
        }

        fun main() {
            println(choose(true, 5))
            println(choose(false, -2))
            println(choose(false, -1))
        }
        """

        try withTemporaryFile(contents: source) { path in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + ".ll").path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let context = try runCodegenPipeline(
                inputPath: path,
                moduleName: "NativeAssignmentTargetIR",
                emit: .llvmIR,
                outputPath: output,
                optLevel: .O2
            )
            let irPath = try #require(context.generatedLLVMIRPath)
            let ir = try String(contentsOfFile: irPath, encoding: .utf8)
            #expect(!ir.isEmpty)
            #expect(ir.contains("define "))
        }

        for optLevel in [OptimizationLevel.O0, .O2] {
            try assertKotlinOutput(
                source,
                moduleName: "NativeAssignmentTargetExecution",
                expected: "16\n30\n11\n",
                optLevel: optLevel
            )
        }
    }

    @Test
    func optimizedTailCallPreservesCapturedVarargAndLambdaBindings() throws {
        try TailrecVarargSpreadLambdaTests().checkTailrecVarargSpreadRebindsFunctionParameter(
            allowDefaultStdlibLibrary: true, optLevel: .O2
        )
    }

    @Test
    func optimizedLongExpressionPreservesOverflowArithmetic() throws {
        try KUU2240OverflowLongExpressionTests().checkFreshStdlibArtifactO2()
    }

    @Test
    func optimizedAdjacentPrefixNotRetainsEvaluation() throws {
        try KUU2337AdjacentPrefixNotTests().checkFreshStdlibArtifactO2()
    }

    @Test
    func optimizedImportedStringCallableReferencePreservesABI() throws {
        try TopLevelStringCallableReferenceExecutionTests().checkReducedReproMatchesKotlinWithFreshStdlibArtifactO2()
    }

    @Test
    func optimizedOverloadedStringCallableReferencePreservesABI() throws {
        try TopLevelStringCallableReferenceExecutionTests().checkOverloadedOriginalMatchesKotlinWithFreshStdlibArtifactO2()
    }

    @Test
    func optimizedWorkerFutureConsumePreservesCallbackRuntimeABI() throws {
        try BundledStdlibExecutionTests().checkTestFutureConsumeSourceStdlibO2()
    }

    @Test
    func optimizedValueClassRetainsBoxedReceiverToStringABI() throws {
        try KUU3902BoxedValueClassToStringTests().checkOptimizedValueClassToStringUnwrapsBoxedReceiverWithStdlibArtifact()
    }

    @Test
    func optimizedSecondaryConstructorPreservesKklibBackingField() throws {
        try CodegenBackendSecondaryConstructorBackingFieldTests().checkTestSecondaryConstructorBackingFieldInKklibO2()
    }
}
#endif

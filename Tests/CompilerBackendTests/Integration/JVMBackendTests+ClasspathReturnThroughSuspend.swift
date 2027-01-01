#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinMembersDistinguishReturnOnlyJvmOverloads() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Calendar {
                val month: String get() = "November"
                @get:JvmName("getMonth")
                internal val monthNumber: Int get() = 11
                fun epoch(): Long = 20L
                @JvmName("epoch")
                internal fun oldEpoch(): Int = 19
                @JvmName("epoch")
                fun epochLabel(): String = "twenty"
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Calendar
            fun main() {
                val calendar = Calendar()
                println(calendar.month)
                println(calendar.epoch())
                println(calendar.epochLabel())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "November\n20\ntwenty\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func directlyCompiledSealedClassImportRetainsWhenExhaustiveness() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            sealed class Plan {
                object Free : Plan()
                object Paid : Plan()
            }
            """
            let (dependency, providerExit, providerDiagnostics) = try m22Build(
                root: root, sources: [("Provider.kt", provider)], name: "dependency.jar", classpath: [stdlib.path]
            )
            try #require(providerExit == 0, "\(providerDiagnostics.map(\.message))")
            let consumer = """
            import fixture.Plan
            fun render(plan: Plan): String = when (plan) {
                Plan.Free -> "free"
                Plan.Paid -> "paid"
            }
            fun main() { println(render(Plan.Paid)) }
            """
            let classpath = [dependency.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Consumer.kt", consumer)], classpath: classpath, mainClass: "ConsumerKt", expected: "paid\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedSuspendNestedCallbacksKeepTheirNominalCarrier() throws {
        // Genuine typed root and flexible-lower controls, not source parsing.
        let unit = JVMKotlinType.named("kotlin/Unit", [], nullable: false)
        let function = JVMKotlinType.function([], unit, receiver: nil, nullable: true,
                                              isSuspend: true, context: [unit], isComposable: true)
        let nested = JVMKotlinType.named("fixture/Holder", [
            .init(type: function, variance: 2), .init(type: function, variance: 2)
        ], nullable: false)
        #expect(function.isRootFunctionType)
        #expect(JVMKotlinType.flexible(function, nested).isRootFunctionType)
        #expect(!nested.isRootFunctionType)
        #expect(!JVMKotlinType.flexible(nested, function).isRootFunctionType)

        try withWorkspace { root in
            let provider = """
            package fixture
            class Holder<A,B>(val left: A, val right: B)
            suspend fun doubleNested(pair: Holder<() -> Unit, () -> Unit>) {}
            suspend fun pairNested(pair: Pair<() -> Unit, () -> Unit>) {}
            suspend fun singleNested(pair: Holder<() -> Unit, String>) {}
            suspend fun rootFunction(callback: () -> Unit) {}
            suspend fun ordinary(pair: Holder<String, String>) {}
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let index = try JVMClasspathIndex.load([library.path], archiveJobs: 1)
            let facade = try #require(index.classes["fixture/ProviderKt"])
            let descriptors = ["doubleNested": "Lfixture/Holder;", "pairNested": "Lkotlin/Pair;",
                               "singleNested": "Lfixture/Holder;", "rootFunction": "Lkotlin/jvm/functions/Function0;",
                               "ordinary": "Lfixture/Holder;"]
            for (name, carrier) in descriptors {
                let method = try #require(facade.methods.first { $0.name == name })
                #expect(method.descriptor == "(\(carrier)Lkotlin/coroutines/Continuation;)Ljava/lang/Object;")
                #expect((method.kotlinFunction?.parameters.first?.callbackShape != nil) == (name == "rootFunction"))
            }
            let manager = SourceManager()
            let context = CompilationContext(options: CompilerOptions(moduleName: "Fixture", inputs: [],
                outputPath: "/unused", emit: .jvmClass, target: .hostDefault(), includeStdlib: false),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner())
            // Match the normal JVM frontend: Pair is provided by its
            // authoritative bundled catalog, not an invented carrier stub.
            try JVMStdlibCatalog.injectDeclarations(into: context)
            try index.inject(into: context)
            let projected = index.declarationFiles.map { String(decoding: manager.contents(of: $0), as: UTF8.self) }.joined(separator: "\n")
            for name in descriptors.keys { #expect(projected.contains("external suspend fun `\(name)`("), "\(name) missing from classpath projection") }
            #expect(projected.contains("`fixture`.`Holder`<() -> `kotlin`.`Unit`, () -> `kotlin`.`Unit`>"))
            #expect(projected.contains("`kotlin`.`Pair`<() -> `kotlin`.`Unit`, () -> `kotlin`.`Unit`>"))
        }
    }

    @Test
    func importedSuspendInterfaceKeepsGenericParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Reminder(val text: String)
            interface Scheduler {
                suspend fun reschedule(reminders: List<Reminder>?): Int
            }
            suspend fun invoke(scheduler: Scheduler): Int =
                scheduler.reschedule(listOf(Reminder("DroidKaigi"))) + scheduler.reschedule(null)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            class Impl : Scheduler {
                override suspend fun reschedule(reminders: List<Reminder>?): Int =
                    reminders?.first()?.text?.length ?: 1
            }
            suspend fun main() {
                val scheduler: Scheduler = Impl()
                println(invoke(scheduler))
                println(scheduler.reschedule(listOf(Reminder("hi"))))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "11\n2\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedOrdinaryInvokeDoesNotAcquireAnOperatorReceiver() throws {
        try withWorkspace { root in
            let provider = """
                package fixture
                fun invoke(value: Int): Int = value + 1
                class ForeignCallable {
                    operator fun invoke(value: Int): Int = value * 3
                }
                class ForeignExtension
                operator fun ForeignExtension.invoke(value: Int): Int = value * 4
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path] + (try m11Runtime()).components(separatedBy: ":")
            let consumer = """
                import fixture.*
                class LocalCallable { operator fun invoke(value: Int): Int = value * 2 }
                fun main() {
                    println(invoke(10))
                    println(fixture.invoke(20))
                    val local = LocalCallable()
                    println(local(3))
                    println(local.invoke(4))
                    val foreign = ForeignCallable()
                    println(foreign(5))
                    println(foreign.invoke(6))
                    val extension = ForeignExtension()
                    println(extension(7))
                    val f: (Int) -> Int = { it + 100 }
                    println(f(8))
                    println(f.invoke(9))
                }
                """
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMOutputInWorkspace(
                    consumer, root: root, expected: "11\n21\n6\n8\n15\n18\n28\n108\n109\n",
                    mode: mode, inputName: "Main.kt", classpath: classpath,
                    mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"]
                )
            }
        }
    }
}
#endif

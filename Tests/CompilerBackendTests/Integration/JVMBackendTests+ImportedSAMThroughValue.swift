#if canImport(Testing)
@testable import CompilerCore
import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinSAMAcceptsNullReferenceArgument() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture

            class Entry(val name: String)
            fun interface Listener {
                fun onChange(current: Entry, previous: Entry?)
            }
            fun notify(listener: Listener) = listener.onChange(Entry("current"), null)
            """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let provider = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            let cp = [root.appendingPathComponent("provider.jar").path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", """
                import fixture.notify

                fun main() = notify { current, previous ->
                    println(current.name + "/" + (previous?.name ?: "missing"))
                }
                """)], name: "app.jar", classpath: cp
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + cp).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "current/missing\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedFlowMemberAndSuspendSamKeepTheirTypeArguments() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let flow = """
            package kotlinx.coroutines.flow
            fun interface FlowCollector<in T> { suspend fun emit(value: T) }
            interface Flow<out T> { suspend fun collect(collector: FlowCollector<T>) }
            """
            let model = """
            package fixture
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.FlowCollector
            data class Entry(val title: String)
            class Provider {
                fun results(): Flow<Entry> = object : Flow<Entry> {
                    override suspend fun collect(collector: FlowCollector<Entry>) = collector.emit(Entry("flow"))
                }
            }
            """
            try flow.write(to: root.appendingPathComponent("Flow.kt"), atomically: true, encoding: .utf8)
            try model.write(to: root.appendingPathComponent("Model.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar").path
            let compiled = try jvmTool("kotlinc", ["Flow.kt", "Model.kt", "-d", dependency], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Provider
            suspend fun main() {
                Provider().results().collect { entry -> println(entry.title) }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "flow\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func kotlinConsumersLinkToExportsUsingImportedValueClasses() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = "package api\n@JvmInline value class ItemId(val value: String)"
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            package consumer
            import api.ItemId
            fun ItemId.label(): String = "item " + value
            fun echo(id: ItemId): ItemId = id
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Labels.kt", source)], name: "labels.jar", classpath: [library.path, stdlib.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let caller = """
            import api.ItemId
            import consumer.echo
            import consumer.label
            fun main() { println(echo(ItemId("24")).label()) }
            """
            try caller.write(to: root.appendingPathComponent("Caller.kt"), atomically: true, encoding: .utf8)
            let classpath = [app.path, library.path].joined(separator: ":")
            let compiledCaller = try jvmTool("kotlinc", ["Caller.kt", "-classpath", classpath, "-d", "caller.jar"], root: root)
            try #require(compiledCaller.exitCode == 0, "\(compiledCaller.stderr)")
            let run = try java(["-Xverify:all", "-cp", [root.appendingPathComponent("caller.jar").path, classpath, stdlib.path].joined(separator: ":"), "CallerKt"])
            #expect(run.stdout == "item 24\n")
        }
    }
}
extension JVMBackendTests {
    @Test
    func erasedObjectNominalBoxRequiresActualImportedCarrierAndDemand() throws {
        try withWorkspace { root in
            let source = """
            package fixture
            class Result<T>(val value: T)
            fun probe(v: kotlin.Result<Int>, n: kotlin.Result<Int>?, own: Result<Int>, plain: Any): Int = 0
            """
            let path = root.appendingPathComponent("Probe.kt").path
            let pathOptions = CompilerOptions(moduleName: "ErasedBoxProbe", inputs: [path],
                outputPath: root.appendingPathComponent("probe.jar").path,
                emit: .jvmJar, target: .hostDefault(),
                jvmClasspath: try m11Runtime().components(separatedBy: ":"))
            let frontend = CompilerDriver(backendPhases: makeBackendPhases).runFrontend(
                options: pathOptions, inMemorySources: [path: Data(source.utf8)])
            let ctx = frontend.context
            try #require(!ctx.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
            let sema = try #require(ctx.sema)
            let probe = try #require(sema.symbols.lookup(fqName: ["fixture", "probe"].map(ctx.interner.intern)))
            let types = try #require(sema.symbols.functionSignature(for: probe)).parameterTypes
            try #require(types.count == 4)
            let carrier = JVMValueType.reference("java/lang/Object", nullable: true)
            var evaluated = 0
            func observe(_ type: TypeID) -> TypeID {
                evaluated += 1
                return type
            }
            // Neither an unrelated physical carrier nor stdlib production
            // may evaluate the deferred specialization operation.
            let unrelated = JVMClasspathIndex.nominalBoxForErasedObject(
                observe(types[0]), carrier: .int, sema: sema, ctx: ctx)
            #expect(unrelated == nil)
            let producer = CompilationContext(options: CompilerOptions(moduleName: "Producer", inputs: [path],
                outputPath: path, emit: .jvmJar, target: .hostDefault(), includeStdlib: false, stdlibOnly: true),
                sourceManager: ctx.sourceManager, diagnostics: DiagnosticEngine(), interner: ctx.interner)
            let production = JVMClasspathIndex.nominalBoxForErasedObject(
                observe(types[0]), carrier: carrier, sema: sema, ctx: producer)
            #expect(production == nil)
            #expect(evaluated == 0)
            let nominal = JVMValueType.reference("kotlin/Result", nullable: false)
            #expect(ctx.jvmImports?.importedValueCarrier(for: nominal)?.descriptor == carrier.descriptor)
            let admitted = JVMClasspathIndex.nominalBoxForErasedObject(
                observe(types[0]), carrier: carrier, sema: sema, ctx: ctx)
            #expect(admitted == nominal)
            #expect(evaluated == 1)
            for type in types.dropFirst() {
                #expect(JVMClasspathIndex.nominalBoxForErasedObject(type, carrier: carrier, sema: sema, ctx: ctx) == nil)
            }
            // Exact semantic nominal identity is insufficient without its
            // admitted physical pair in the active imported classpath.
            let missing = CompilationContext(options: pathOptions, sourceManager: ctx.sourceManager,
                diagnostics: DiagnosticEngine(), interner: ctx.interner)
            #expect(JVMClasspathIndex.nominalBoxForErasedObject(
                types[0], carrier: carrier, sema: sema, ctx: missing) == nil)
        }
    }
}
extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func importedResultFunctionBoundariesPreserveNominalBoxes(mode: EmitMode, official: Bool) throws {
        let runtime = official ? try m11Runtime().components(separatedBy: ":") : [try ownStdlibLibrary().path]
        try withWorkspace { root in
            let provider = """
            package fixture
            fun input(f: (Result<Int>) -> Int): Int = f(Result.success(42))
            fun output(f: (Int) -> Result<Int>): Int = f(42).getOrThrow()
            fun nullableInput(f: (Result<String?>) -> String?): String? =
                f(Result.success(null))
            fun nullableOutput(f: () -> Result<String?>): String? = f().getOrThrow()
            fun failureInput(error: Throwable, f: (Result<Int>) -> Throwable?): Boolean =
                f(Result.failure(error)) === error
            fun failureOutput(error: Throwable, f: () -> Result<Int>): Boolean =
                f().exceptionOrNull() === error
            fun ordinary(f: (Int) -> Int): Int = f(5)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let pinned = root.appendingPathComponent("pinned.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", pinned.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = """
            import fixture.*
            fun main() {
                println(input { it.getOrThrow() })
                println(output { Result.success(it) })
                println(nullableInput { it.getOrThrow() })
                println(nullableOutput { Result.success<String?>(null) })
                val error = IllegalArgumentException("failure")
                println(failureInput(error) { it.exceptionOrNull() })
                println(failureOutput(error) { Result.failure<Int>(error) })
                println(ordinary { it + 1 })
            }
            """
            let expected = "42\n42\nnull\nnull\ntrue\ntrue\n6\n"
            // A pinned producer sends nominal boxes to generated lambdas and
            // expects a nominal box back, including a successful null payload.
            try assertJVMAppOutput(root: root, sources: [("Main.kt", consumer)],
                name: mode == .jvmJar ? "consumer.jar" : "consumer-classes", mode: mode,
                classpath: [pinned.path] + runtime, expected: expected)

            // Reverse direction: generated function-value invocation must box
            // and unbox exactly once when calling a pinned Kotlin lambda.
            let (generated, exit, diagnostics) = try m22Build(root: root,
                sources: [("Provider.kt", provider)], name: mode == .jvmJar ? "generated.jar" : "generated-classes",
                mode: mode, classpath: runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let compiledCaller = try jvmTool("kotlinc", ["Main.kt", "-classpath", generated.path, "-d", "caller.jar"], root: root)
            try #require(compiledCaller.exitCode == 0, "\(compiledCaller.stderr)")
            let run = try java(["-Xverify:all", "-cp", ([root.appendingPathComponent("caller.jar").path, generated.path] + runtime).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == expected)
        }
    }
}
#endif

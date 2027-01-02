#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedConstructorsKeepKotlinParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture

            interface Qualifier
            class Item(val qualifiers: Set<Qualifier>, val path: String, vararg val tags: String)
            class Box<T>(val values: List<T>, val fallback: T?)
            """.write(to: root.appendingPathComponent("Item.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("item.jar")
            let compiled = try jvmTool("kotlinc", ["Item.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import fixture.Box
            import fixture.Item

            fun main() {
                val item = Item(setOf(), "path", "a", "b")
                val box = Box(listOf(1, 2), null)
                println(item.path + item.qualifiers.size + item.tags.size + box.values.size)
            }
            """
            let classpath = [library.path, own.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "path022\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathNonInlineContextLambdaParameterKeepsItsContext() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            class Token(val value: String)
            context(token: Token)
            fun read(): String = token.value
            fun <A, R> runWith(value: A, action: context(A) () -> R): R = action(value)
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Token
            import api.read
            import api.runWith
            fun main() {
                println(runWith(Token("plain")) { read() })
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "plain\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedCoroutineSingletonUsesDependencyInstance() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package kotlinx.coroutines
            import kotlin.coroutines.AbstractCoroutineContextElement
            import kotlin.coroutines.CoroutineContext
            object FixtureKey : CoroutineContext.Key<NonCancellable>
            object NonCancellable : AbstractCoroutineContextElement(FixtureKey) {
                override fun toString(): String = "dependency instance"
            }
            open class FixtureLoop : AbstractCoroutineContextElement(FixtureKey) {
                val isActive: Boolean get() = false
            }
            val CoroutineContext.isActive: Boolean get() = true
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let index = try JVMClasspathIndex.load([library.path])
            let getter = try #require(CoroutineClasspathLibrary.contextIsActive.select(in: index))
            #expect(getter.owner == "kotlinx/coroutines/ProviderKt")
            #expect(getter.descriptor == "(Lkotlin/coroutines/CoroutineContext;)Z")
            let classpath = [library.path, own.path]
            let source = """
            import kotlin.coroutines.CoroutineContext
            import kotlinx.coroutines.FixtureLoop
            import kotlinx.coroutines.NonCancellable
            import kotlinx.coroutines.isActive
            fun main() {
                val context: CoroutineContext = NonCancellable
                println(context.toString())
                println(context.isActive)
                println(FixtureLoop().isActive)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "dependency instance\ntrue\nfalse\n")
        }
    }
}
extension JVMBackendTests {
    @Test
    func importedCoroutineDispatcherOwnsItsGenericInterception() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            // The pinned kotlinc distribution includes its actual coroutines
            // provider; no synthetic replacement or network dependency.
            let stdlib = try #require(runtime.first)
            let coroutines = URL(fileURLWithPath: stdlib)
                .deletingLastPathComponent()
                .appendingPathComponent("kotlinx-coroutines-core-jvm.jar").path
            try #require(FileManager.default.fileExists(atPath: coroutines))
            let classpath = runtime + [coroutines]
            let source = """
                import kotlin.coroutines.*
                import kotlinx.coroutines.*

                class Done<T>(override val context: CoroutineContext) : Continuation<T> {
                    override fun resumeWith(result: Result<T>) { println(result.getOrThrow()) }
                }
                fun <T> direct(dispatcher: CoroutineDispatcher, completion: Continuation<T>): Continuation<T> =
                    dispatcher.interceptContinuation(completion)
                fun <T> CoroutineDispatcher.implicit(completion: Continuation<T>): Continuation<T> =
                    interceptContinuation(completion)
                fun <T> indirect(dispatcher: ContinuationInterceptor, completion: Continuation<T>): Continuation<T> =
                    dispatcher.interceptContinuation(completion)
                fun asContext(dispatcher: CoroutineDispatcher): CoroutineContext = dispatcher
                fun asInterceptor(dispatcher: CoroutineDispatcher): ContinuationInterceptor = dispatcher
                class Local {
                    fun <T> interceptContinuation(value: T): T = value
                }
                fun main() {
                    val dispatcher = Dispatchers.Unconfined
                    direct(dispatcher, Done<Int>(dispatcher)).resumeWith(Result.success(7))
                    dispatcher.implicit(Done<String>(dispatcher)).resumeWith(Result.success("eight"))
                    indirect(asInterceptor(dispatcher), Done<Int>(asContext(dispatcher))).resumeWith(Result.success(9))
                    println(Local().interceptContinuation(11))
                }
                """
            let path = root.appendingPathComponent("Main.kt")
            try source.write(to: path, atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["Main.kt", "-cp", classpath.joined(separator: ":"), "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let referenceRun = try java(["-Xverify:all", "-cp", ([root.appendingPathComponent("reference.jar").path] + classpath).joined(separator: ":"), "MainKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "7\neight\n9\n11\n")

            let options = CompilerOptions(moduleName: "DispatcherProvider", inputs: [path.path],
                outputPath: root.appendingPathComponent("probe.jar").path,
                emit: .jvmJar, target: .hostDefault(), jvmClasspath: classpath)
            let frontend = CompilerDriver(backendPhases: makeBackendPhases).runFrontend(
                options: options, inMemorySources: [path.path: Data(source.utf8)])
            let ctx = frontend.context
            try #require(!ctx.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
            let sema = try #require(ctx.sema)
            let fqName = ["kotlinx", "coroutines", "CoroutineDispatcher"].map(ctx.interner.intern)
            let nominals = sema.symbols.lookupAll(fqName: fqName).filter {
                sema.symbols.symbol($0)?.kind == .class
            }
            let nominal = try #require(nominals.first)
            #expect(nominals.count == 1)
            let site = try #require(sema.symbols.symbol(nominal)?.declSite)
            #expect(ctx.sourceManager.jvmProvenance(of: site.start.file) == .importedClassfile)
            let members = sema.symbols.children(of: nominal).filter {
                sema.symbols.symbol($0)?.name == ctx.interner.intern("interceptContinuation")
            }
            let member = try #require(members.first)
            #expect(members.count == 1)
            #expect(sema.symbols.externalLinkName(for: member) == nil)
            let physical = try #require(ctx.jvmImports?.method(for: member))
            #expect(physical.owner == "kotlinx/coroutines/CoroutineDispatcher")
            #expect(physical.descriptor == "(Lkotlin/coroutines/Continuation;)Lkotlin/coroutines/Continuation;")
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.typeParameterSymbols.count == 1)

            for mode: EmitMode in [.jvmClass, .jvmJar] {
                let (artifact, exit, diagnostics) = try m22Build(
                    root: root, sources: [("Main.kt", source)],
                    name: mode == .jvmClass ? "classes" : "app.jar",
                    mode: mode, classpath: classpath
                )
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = ([artifact.path] + classpath).joined(separator: ":")
                let execution = try java(["-Xverify:all", "-cp", cp, "MainKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == referenceRun.stdout)
                #expect(execution.stderr.isEmpty)
                let bytecode = try jvmTool("javap", ["-classpath", cp, "-c", "-p", "MainKt"], root: root)
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                let descriptor = "interceptContinuation:(Lkotlin/coroutines/Continuation;)Lkotlin/coroutines/Continuation;"
                #expect(bytecode.stdout.contains("kotlinx/coroutines/CoroutineDispatcher." + descriptor))
                #expect(bytecode.stdout.contains("kotlin/coroutines/ContinuationInterceptor." + descriptor))
                #expect(!bytecode.stdout.contains("kk_continuation_interceptor_intercept_continuation"))
            }
        }
    }
}
#endif

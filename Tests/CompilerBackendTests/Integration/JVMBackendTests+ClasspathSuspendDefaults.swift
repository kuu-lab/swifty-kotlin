#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func importedSuspendDefaultsPreserveExtensionReceiverAndNamedMasks(multifile: Bool) throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let scale = "suspend fun scale(value: Int = 6, factor: Int = 7): Int = value * factor"
            let decorate = """
            suspend fun String.decorate(prefix: String = "[", suffix: String = "]"): String =
                prefix + this + suffix
            """
            let header = "@file:JvmName(\"SharedFacade\")\n@file:JvmMultifileClass\npackage fixture\n"
            let sources = multifile
                ? [("Scale.kt", header + scale), ("Decorate.kt", header + decorate)]
                : [("Provider.kt", "package fixture\n" + scale + "\n" + decorate)]
            for (name, source) in sources {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", sources.map { $0.0 } + ["-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let consumer = """
            import fixture.decorate as decorateImported
            import fixture.scale
            suspend fun main() {
                println(scale())
                println(scale(factor = 3))
                println(scale(2, 4))
                val text: String? = "hello"
                val missing: String? = null
                println(text?.decorateImported(suffix = "!"))
                println(missing?.decorateImported())
            }
            """
            try assertJVMAppOutput(
                root: root, sources: [("Consumer.kt", consumer)], classpath: [library.path, own.path],
                mainClass: "ConsumerKt", expected: "42\n18\n8\n[hello!\nnull\n"
            )
        }
    }
}
extension JVMBackendTests {
    @Test
    func inheritedImportedSuspendReceiveUsesItsActualInterface() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let stdlib = try #require(runtime.first)
            let coroutines = URL(fileURLWithPath: stdlib).deletingLastPathComponent()
                .appendingPathComponent("kotlinx-coroutines-core-jvm.jar").path
            try #require(FileManager.default.fileExists(atPath: coroutines))
            let classpath = runtime + [coroutines]
            let readers = """
                import kotlinx.coroutines.channels.Channel
                import kotlinx.coroutines.channels.ReceiveChannel
                suspend fun get(ch: Channel<Int>): Int = ch.receive()
                suspend fun nullable(ch: Channel<String?>): String? = ch.receive()
                suspend fun outProjected(ch: Channel<out String?>): String? = ch.receive()
                suspend fun inProjected(ch: Channel<in String>): Any? = ch.receive()
                suspend fun starProjected(ch: Channel<*>): Any? = ch.receive()
                suspend fun safeNullable(ch: Channel<String?>?): String? = ch?.receive()
                suspend fun safeNonNull(ch: Channel<Int>?): Int? = ch?.receive()
                suspend fun getInterface(ch: ReceiveChannel<String>): String = ch.receive()
                class Local { suspend fun receive(): Int = 41 }
                suspend fun userReceive(ch: Local): Int = ch.receive()
                """
            // The driver uses the real library; it stays separate from the
            // reader artifact so unrelated runBlocking/throwable projections
            // cannot mask the receive invocation being checked.
            let driver = """
                import kotlinx.coroutines.*
                import kotlinx.coroutines.channels.Channel
                import kotlinx.coroutines.channels.ClosedReceiveChannelException

                fun main() = runBlocking {
                    val ints = Channel<Int>(1)
                    ints.send(42)
                    println(get(ints))
                    val nulls = Channel<String?>(1)
                    nulls.send(null)
                    println(nullable(nulls) == null)
                    val out = Channel<String?>(1)
                    out.send("out")
                    println(outProjected(out))
                    val input = Channel<Any?>(1)
                    input.send(9)
                    println(inProjected(input))
                    val star = Channel<Int>(1)
                    star.send(11)
                    println(starProjected(star))
                    println(safeNullable(null))
                    println(safeNonNull(null))
                    val safe = Channel<Int>(1)
                    safe.send(12)
                    println(safeNonNull(safe))
                    val rendezvous = Channel<Int>(0)
                    val sender = launch { rendezvous.send(13) }
                    println(get(rendezvous))
                    sender.join()
                    val closed = Channel<Int>(1)
                    closed.close()
                    try { get(closed); println("missing") }
                    catch (_: ClosedReceiveChannelException) { println("closed") }
                    val iface = Channel<String>(1)
                    iface.send("interface")
                    println(getInterface(iface))
                    println(userReceive(Local()))
                }
                """
            let readerPath = root.appendingPathComponent("Readers.kt")
            try readers.write(to: readerPath, atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Driver.kt"), atomically: true, encoding: .utf8)
            let cp = classpath.joined(separator: ":")
            let reference = root.appendingPathComponent("reference.jar")
            let provider = try jvmTool("kotlinc", ["Readers.kt", "-cp", cp, "-d", reference.path], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")
            let driverJar = root.appendingPathComponent("driver.jar")
            let driverCompiled = try jvmTool("kotlinc", ["Driver.kt", "-cp", reference.path + ":" + cp, "-d", driverJar.path], root: root)
            try #require(driverCompiled.exitCode == 0, "\(driverCompiled.stderr)")
            let oracle = try java(["-Xverify:all", "-cp", [reference.path, driverJar.path, cp].joined(separator: ":"), "DriverKt"])
            try #require(oracle.exitCode == 0, "\(oracle.stderr)")
            #expect(oracle.stdout == "42\ntrue\nout\n9\n11\nnull\nnull\n12\n13\nclosed\ninterface\n41\n")

            let frontend = CompilerDriver(backendPhases: makeBackendPhases).runFrontend(
                options: CompilerOptions(moduleName: "InheritedReceive", inputs: [readerPath.path],
                    outputPath: root.appendingPathComponent("probe.jar").path,
                    emit: .jvmJar, target: .hostDefault(), jvmClasspath: classpath),
                inMemorySources: [readerPath.path: Data(readers.utf8)])
            let ctx = frontend.context
            try #require(!ctx.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let channelOwner = "kotlinx/coroutines/channels/Channel"
            let receiveOwner = "kotlinx/coroutines/channels/ReceiveChannel"
            #expect(ctx.jvmSemaImports?.projectedDirectInterfaceSuspendMemberOwners(
                owner: channelOwner, name: "receive", arity: 0) == [receiveOwner])
            let declared = sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "channels", "Channel", "receive"].map(ctx.interner.intern))
            #expect(!declared.contains { sema.symbols.externalLinkName(for: $0) == "kk_channel_receive" })
            var importedCalls = 0
            var userCalls = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id), ctx.sourceManager.path(of: range.start.file) == readerPath.path else { continue }
                let name: InternedString
                switch ast.arena.expr(id) {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _): name = member
                default: continue
                }
                guard ctx.interner.resolve(name) == "receive" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                if let method = ctx.jvmImports?.method(for: binding.chosenCallee) {
                    #expect(method.owner == receiveOwner)
                    #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
                    importedCalls += 1
                } else {
                    #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["Local", "receive"].map(ctx.interner.intern))
                    userCalls += 1
                }
            }
            #expect(importedCalls == 8)
            #expect(userCalls == 1)
            for mode: EmitMode in [.jvmClass, .jvmJar] {
                let (artifact, exit, diagnostics) = try m22Build(root: root, sources: [("Readers.kt", readers)],
                    name: mode == .jvmClass ? "classes" : "app.jar", mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let executionCP = [artifact.path, driverJar.path, cp].joined(separator: ":")
                let run = try java(["-Xverify:all", "-cp", executionCP, "DriverKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == oracle.stdout)
                #expect(run.stderr.isEmpty)
                let bytecode = try jvmTool("javap", ["-classpath", executionCP, "-c", "-p", "ReadersKt"], root: root)
                try #require(bytecode.exitCode == 0)
                #expect(bytecode.stdout.contains(receiveOwner + ".receive:(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;"))
                #expect(!bytecode.stdout.contains("kk_channel_receive"))
            }
        }
    }

    @Test
    func projectedSuspendInheritanceRequiresAnActualDirectInterfaceEdge() throws {
        try withWorkspace { root in
            let provider = """
                package fixture
                interface Parent { suspend fun receive(): String }
                interface Child : Parent
                interface Transitive : Child
                interface Ordinary { fun receive(): String }
                interface OrdinaryChild : Ordinary
                interface Unrelated
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let providerJar = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", providerJar.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let path = root.appendingPathComponent("Consumer.kt").path
            let source = """
                import fixture.*
                fun touch(a: Child, b: Transitive, c: OrdinaryChild, d: Unrelated) {}
                """
            let runtime = try m11Runtime().components(separatedBy: ":")
            let context = CompilationContext(options: CompilerOptions(moduleName: "SuspendInheritance",
                inputs: [path], outputPath: root.appendingPathComponent("unused").path,
                emit: .jvmClass, target: .hostDefault(), jvmClasspath: [providerJar.path] + runtime),
                sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner())
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
            try JVMPreparationPhase().run(context)
            let imports = try #require(context.jvmSemaImports)
            #expect(imports.projectedDirectInterfaceSuspendMemberOwners(owner: "fixture/Child", name: "receive", arity: 0) == ["fixture/Parent"])
            for owner in ["fixture/Transitive", "fixture/OrdinaryChild", "fixture/Unrelated", "fixture/Missing"] {
                #expect(imports.projectedDirectInterfaceSuspendMemberOwners(owner: owner, name: "receive", arity: 0).isEmpty)
            }
            #expect(imports.projectedDirectInterfaceSuspendMemberOwners(owner: "fixture/Child", name: "receive", arity: 1).isEmpty)
        }
    }
}
#endif

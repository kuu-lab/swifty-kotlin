#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test func coroutineMemberBuilderPreservesReceiverAndArgumentOrder() throws {
        let path = "/virtual/CoroutineMemberOrder.kt"
        let source = """
        import kotlin.coroutines.*
        fun receiver(x: Continuation<String>): Continuation<String> = x
        fun argument(): String = "ok"
        fun resultReceiver(x: Result<String>): Result<String> = x
        fun <T> Result<T>.isSuccess(): Boolean = false
        fun shadow(x: Result<String>): Boolean = resultReceiver(x).isSuccess()
        fun intrinsic(x: Result<String>): Boolean = resultReceiver(x).isSuccess
        fun exercise(x: Continuation<String>) {
            receiver(x).resume(argument())
        }
        """
        let options = CompilerOptions(
            moduleName: "CoroutineMemberOrder", inputs: [path],
            outputPath: "/virtual/CoroutineMemberOrder.jar", emit: .jvmJar, target: .hostDefault()
        )
        let frontend = CompilerDriver().runFrontend(
            options: options, inMemorySources: [path: Data(source.utf8)]
        )
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)
        let exercise = try #require(program.functions.first { $0.reference.name == "exercise" })
        let calls = exercise.instructions.compactMap { instruction -> String? in
            switch instruction {
            case let .call(function, _, _): return function.name
            case let .foreignCall(method, _, _, _) where method.owner == "kotlin/coroutines/Continuation":
                return method.name
            default: return nil
            }
        }
        #expect(calls == ["receiver", "argument", "resumeWith"])
        func resultPath(_ name: String) throws -> [String] {
            let function = try #require(program.functions.first { $0.reference.name == name })
            return function.instructions.compactMap { instruction in
                switch instruction {
                case let .call(target, _, _): return target.name
                case .instanceOf(_, "kotlin/Result$Failure", _): return "instanceof Failure"
                default: return nil
                }
            }
        }
        #expect(try resultPath("intrinsic") == ["resultReceiver", "instanceof Failure"])
        #expect(try resultPath("shadow") == ["resultReceiver", "isSuccess"])
    }
}
extension JVMBackendTests {
    @Test
    func importedJobDefaultedCancelReplacesOnlyBootstrapArity() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let stdlib = try #require(runtime.first)
            let coroutines = URL(fileURLWithPath: stdlib).deletingLastPathComponent()
                .appendingPathComponent("kotlinx-coroutines-core-jvm.jar").path
            try #require(FileManager.default.fileExists(atPath: coroutines))
            let classpath = runtime + [coroutines]
            // Explicit real JDK parameter type isolates the defaulted-member
            // ownership issue from selected classpath JDK dependency discovery.
            let methods = """
                import kotlinx.coroutines.Job
                import kotlinx.coroutines.CompletableJob
                import java.util.concurrent.CancellationException
                fun stop(job: Job) { job.cancel() }
                fun stopCause(job: Job, cause: CancellationException?) { job.cancel(cause) }
                fun stopCompletable(job: CompletableJob) { job.cancel() }
                fun stopSafe(job: Job?) { job?.cancel() }
                class Local {
                    fun cancel(): Int = 11
                    fun cancel(value: Int): Int = value
                }
                fun namesake(): Int = Local().cancel() + Local().cancel(12)
                """
            let driver = """
                import kotlinx.coroutines.Job
                import java.util.concurrent.CancellationException
                fun main() {
                    val first = Job()
                    println(first.isActive)
                    stop(first)
                    println(first.isCancelled)
                    val second = Job()
                    val cause = CancellationException("cause")
                    var observed: Throwable? = null
                    second.invokeOnCompletion { observed = it }
                    stopCause(second, cause)
                    println(second.isCancelled)
                    println(observed === cause)
                    val third = Job()
                    stopCompletable(third)
                    println(third.isCancelled)
                    val fourth = Job()
                    stopSafe(fourth)
                    println(fourth.isCancelled)
                    stopSafe(null)
                    val fifth = Job()
                    stopCause(fifth, null)
                    println(fifth.isCancelled)
                    println(namesake())
                }
                """
            let path = root.appendingPathComponent("Methods.kt")
            try methods.write(to: path, atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Driver.kt"), atomically: true, encoding: .utf8)
            let cp = classpath.joined(separator: ":")
            let reference = try jvmTool("kotlinc", ["Methods.kt", "-cp", cp, "-d", "reference-methods.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let referenceMethods = root.appendingPathComponent("reference-methods.jar").path
            let driverCompile = try jvmTool("kotlinc", ["Driver.kt", "-cp", referenceMethods + ":" + cp, "-d", "driver.jar"], root: root)
            try #require(driverCompile.exitCode == 0, "\(driverCompile.stderr)")
            let driverJar = root.appendingPathComponent("driver.jar").path
            let referenceRun = try java(["-Xverify:all", "-cp", [referenceMethods, driverJar, cp].joined(separator: ":"), "DriverKt"])
            try #require(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
            #expect(referenceRun.stdout == "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n23\n")

            let frontend = CompilerDriver(backendPhases: makeBackendPhases).runFrontend(
                options: CompilerOptions(moduleName: "JobDefault", inputs: [path.path],
                    outputPath: root.appendingPathComponent("probe.jar").path,
                    emit: .jvmJar, target: .hostDefault(), jvmClasspath: classpath),
                inMemorySources: [path.path: Data(methods.utf8)])
            let ctx = frontend.context
            try #require(!ctx.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
            let sema = try #require(ctx.sema)
            let owner = ["kotlinx", "coroutines", "Job"].map(ctx.interner.intern)
            let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
            let cancelName = ctx.interner.intern("cancel")
            let members = sema.symbols.children(of: nominal).filter {
                sema.symbols.symbol($0)?.fqName == owner + [cancelName]
            }
            let member = try #require(members.first)
            #expect(members.count == 1)
            #expect(sema.symbols.externalLinkName(for: member) == nil)
            let physical = try #require(ctx.jvmImports?.method(for: member))
            #expect(physical.owner == "kotlinx/coroutines/Job")
            #expect(physical.descriptor == "(Ljava/util/concurrent/CancellationException;)V")
            let defaultMethod = try #require(ctx.jvmImports?.importedDefaultMethods[member])
            #expect(defaultMethod.name == "cancel$default")
            let defaultDescriptor = "(Lkotlinx/coroutines/Job;Ljava/util/concurrent/CancellationException;ILjava/lang/Object;)V"
            #expect(defaultMethod.descriptor == defaultDescriptor)
            let physicalJob = try #require(ctx.jvmImports?.hierarchyClassInfo(physical.owner))
            let directHelpers = physicalJob.defaultArgumentMethods.filter {
                $0.name == defaultMethod.name && $0.descriptor == defaultDescriptor && $0.isStatic
            }
            let expectedDefaultOwner: String
            if directHelpers.isEmpty {
                let legacy = try #require(ctx.jvmImports?.hierarchyClassInfo(physical.owner + "$DefaultImpls"))
                #expect(legacy.defaultArgumentMethods.filter {
                    $0.name == defaultMethod.name && $0.descriptor == defaultDescriptor && $0.isStatic
                }.count == 1)
                expectedDefaultOwner = legacy.name
            } else {
                #expect(directHelpers.count == 1)
                expectedDefaultOwner = physicalJob.name
            }
            #expect(defaultMethod.owner == expectedDefaultOwner)
            #expect(sema.symbols.functionSignature(for: member)?.valueParameterHasDefaultValues == [true])

            for mode: EmitMode in [.jvmClass, .jvmJar] {
                let (artifact, exit, diagnostics) = try m22Build(
                    root: root, sources: [("Methods.kt", methods)],
                    name: mode == .jvmClass ? "classes" : "app.jar", mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let executionClasspath = [artifact.path, driverJar, cp].joined(separator: ":")
                let run = try java(["-Xverify:all", "-cp", executionClasspath, "DriverKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == referenceRun.stdout)
                #expect(run.stderr.isEmpty)
                let bytecode = try jvmTool("javap", ["-classpath", executionClasspath, "-c", "-p", "MethodsKt"], root: root)
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                #expect(bytecode.stdout.contains(expectedDefaultOwner + ".cancel$default:" + defaultDescriptor))
                #expect(bytecode.stdout.contains("cancel:(Ljava/util/concurrent/CancellationException;)V"))
                #expect(!bytecode.stdout.contains("kk_job_cancel"))
            }
        }
    }
}
#endif

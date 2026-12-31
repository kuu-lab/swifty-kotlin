#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedNominalCallablePropertiesUseOrdinaryGetter(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let provider = """
                package callableprovider
                class Pulse {
                    var trace: String = ""
                }
                class Callable(private val pulse: Pulse) : () -> Int {
                    override fun invoke(): Int { pulse.trace += "i"; return 19 }
                }
                class Holder(private val pulse: Pulse) {
                    val callable: Callable
                        get() { pulse.trace += "g"; return Callable(pulse) }
                }
                class Factory(private val pulse: Pulse) {
                    fun receiver(): Holder { pulse.trace += "r"; return Holder(pulse) }
                }
                """
            let consumer = """
                package callableconsumer
                import callableprovider.Holder
                import callableprovider.Factory
                fun implicit(holder: Holder): Int = holder.callable()
                fun receiverOnce(factory: Factory): Int = factory.receiver().callable()
                fun explicit(holder: Holder): Int = holder.callable.invoke()
                fun safe(holder: Holder?): Int? = holder?.callable()
                class LocalHolder(val callable: callableprovider.Callable)
                fun local(holder: LocalHolder): Int = holder.callable()
                fun reflection(property: kotlin.reflect.KProperty0<Int>): Int = property.getter()
                """
            let oracle = """
                import callableprovider.*
                import callableconsumer.*
                val sample = 23
                fun main() {
                    val pulse = Pulse()
                    println(implicit(Holder(pulse)))
                    println(pulse.trace)
                    pulse.trace = ""
                    println(receiverOnce(Factory(pulse)))
                    println(pulse.trace)
                    pulse.trace = ""
                    println(explicit(Holder(pulse)))
                    println(pulse.trace)
                    pulse.trace = ""
                    println(safe(null))
                    println(pulse.trace.isEmpty())
                    println(safe(Holder(pulse)))
                    println(pulse.trace)
                    pulse.trace = ""
                    println(local(LocalHolder(Callable(pulse))))
                    println(pulse.trace)
                    println(reflection(::sample))
                }
                """
            let wrong = """
                import callableprovider.Holder
                fun wrong(holder: Holder): String = holder.callable()
                """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            try wrong.write(to: root.appendingPathComponent("Wrong.kt"), atomically: true, encoding: .utf8)
            let imported = root.appendingPathComponent("provider.jar")
            let providerBuild = try jvmTool("kotlinc", ["Provider.kt", "-d", imported.path], root: root)
            try #require(providerBuild.exitCode == 0, "\(providerBuild.stderr)")
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", imported.path, "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let caller = root.appendingPathComponent("oracle.jar")
            let callerBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path + ":" + imported.path,
                "-d", caller.path], root: root)
            try #require(callerBuild.exitCode == 0, "\(callerBuild.stderr)")
            let referenceRun = try java(["-cp", ([reference.path, imported.path, caller.path] + runtime).joined(separator: ":"), "OracleKt"])
            #expect(referenceRun.stdout == "19\ngi\n19\nrgi\n19\ngi\nnull\ntrue\n19\ngi\n19\ni\n23\n")
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Consumer.kt", consumer)],
                name: mode == .jvmJar ? "consumer.jar" : "consumer-classes", mode: mode,
                classpath: [imported.path] + runtime)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appCP = ([app.path, imported.path, caller.path] + runtime).joined(separator: ":")
            let run = try java(["-cp", appCP, "OracleKt"])
            #expect(run.stdout == referenceRun.stdout)
            #expect(run.stderr.isEmpty)
            let listing = try javap(["-p", "-c", "-classpath", appCP, "callableconsumer.ConsumerKt"])
            for method in ["implicit", "receiverOnce", "explicit", "safe"] {
                let body = try #require(listing.stdout.components(separatedBy: " " + method + "(").dropFirst().first?
                    .components(separatedBy: "  public static ").first)
                #expect(body.components(separatedBy: "callableprovider/Holder.getCallable:()Lcallableprovider/Callable;").count == 2)
            }
            let reflection = try #require(listing.stdout.components(separatedBy: " reflection(").dropFirst().first?
                .components(separatedBy: "  public static ").first)
            #expect(reflection.components(separatedBy: "kotlin/reflect/KProperty0.getGetter:()Lkotlin/reflect/KProperty0$Getter;").count == 2)
            #expect(reflection.contains("kotlin/jvm/functions/Function0.invoke:()Ljava/lang/Object;"))
            let officialNegative: CommandResult
            do {
                officialNegative = try jvmTool("kotlinc", ["Wrong.kt", "-cp", imported.path, "-d", "wrong-reference.jar"], root: root)
            } catch let CommandRunnerError.nonZeroExit(result) {
                officialNegative = result
            }
            try #require(officialNegative.exitCode != 0)
            #expect(officialNegative.stderr.contains("return type mismatch"), "\(officialNegative.stderr)")
            let (_, negativeExit, negativeDiagnostics) = try m22Build(root: root, sources: [("Wrong.kt", wrong)],
                name: mode == .jvmJar ? "wrong.jar" : "wrong-classes", mode: mode, classpath: [imported.path] + runtime)
            #expect(negativeExit != 0)
            #expect(negativeDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0469" })
        }
    }
}
#endif

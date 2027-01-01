#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kClassCastsUseDeclaredJvmProvider(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package castprobe
                import kotlin.reflect.KClass
                import kotlin.reflect.full.cast
                import kotlin.reflect.full.safeCast as maybeCast
                fun <T : Any> checked(type: KClass<T>, value: Any?): T = type.cast(value)
                fun <T : Any> nullable(type: KClass<T>, value: Any?): T? = type.maybeCast(value)
                fun cast(value: String): String = "local:" + value
                """
            let driver = """
                import castprobe.*
                open class Base
                class Derived : Base()
                fun main() {
                    val text = String(charArrayOf('o', 'k'))
                    val child = Derived()
                    println(checked(String::class, text) === text)
                    println(nullable(String::class, text) === text)
                    println(checked(Base::class, child) === child)
                    println(nullable(Base::class, child) === child)
                    println(checked(Int::class, 7))
                    println(nullable(Int::class, 7))
                    println(nullable(Int::class, 7L) == null)
                    println(nullable(String::class, null) == null)
                    println(nullable(String::class, 7) == null)
                    for (value in listOf(null, 7)) {
                        try { checked(String::class, value); println("unexpected") }
                        catch (e: TypeCastException) { println(e.message) }
                    }
                    println(cast("control"))
                }
                """
            let expected = "true\ntrue\ntrue\ntrue\n7\n7\ntrue\ntrue\ntrue\nValue cannot be cast to kotlin.String\nValue cannot be cast to kotlin.String\nlocal:control\n"
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let oracle = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let referenceRun = try java(["-Xverify:all", "-cp", ([reference.path, oracle.path] + classpath).joined(separator: ":"), "OracleKt"])
                #expect(referenceRun.exitCode == 0, "\(referenceRun.stderr)")
                #expect(referenceRun.stdout == expected)
                #expect(referenceRun.stderr.isEmpty)
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "casts-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (app, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let appCP = [app.path, oracle.path, ownStdlib.path].joined(separator: ":")
                let execution = try java(["-Xverify:all", "-cp", appCP, "OracleKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", appCP, "castprobe.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                for method in ["cast", "safeCast"] {
                    #expect(listing.stdout.contains("Method kotlin/reflect/full/KClasses.\(method):(Lkotlin/reflect/KClass;Ljava/lang/Object;)Ljava/lang/Object;"))
                }
            }
        }
    }

}
#endif

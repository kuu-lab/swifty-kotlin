#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaSamOverloadPrefersNonGenericTaskForImplicitLambda() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            import java.util.concurrent.Callable;

            public class Transaction {
                public void run(Runnable task) {
                    System.out.println("runnable");
                    task.run();
                }
                public <T> T run(Callable<T> task) throws Exception {
                    System.out.println("callable");
                    return task.call();
                }
            }
            """.write(to: root.appendingPathComponent("Transaction.java"), atomically: true, encoding: .utf8)
            let path = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", path, "Transaction.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let classpath = [path, stdlib.path]
            let source = """
            import fixture.Transaction
            import java.util.concurrent.Callable

            fun main() {
                val tx = Transaction()
                tx.run {
                    println("body")
                }
                println(tx.run(Callable { 42 }))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "runnable\nbody\ncallable\n42\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func jvmOverloadsConstructorsExposeDefaultMasksToJava() throws {
        try withWorkspace { root in
            let source = """
            package fixture
            class View @JvmOverloads constructor(
                val label: String = "default", val key: Int, val style: Int = key + 1
            ) {
                fun description(): String = "$label:$key:$style"
            }
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("View.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            try """
            import fixture.View;
            public class Inflate {
                public static void main(String[] args) throws Exception {
                    System.out.println(View.class.getConstructor(int.class).newInstance(4).description());
                    System.out.println(new View("explicit", 5).description());
                    System.out.println(new View("explicit", 5, 20).description());
                }
            }
            """.write(to: root.appendingPathComponent("Inflate.java"), atomically: true, encoding: .utf8)
            let compiler = try jvmTool("javac", ["-cp", app.path, "Inflate.java"], root: root)
            try #require(compiler.exitCode == 0, "\(compiler.stderr)")
            let run = try java(["-Xverify:all", "-cp", root.path + ":" + app.path, "Inflate"])
            #expect(run.stdout == "default:4:5\nexplicit:5:6\nexplicit:5:20\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledKTypeArgumentsReflectVarianceAndStars() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.typeOf

            class Session {
                fun data(): MutableList<out String?> = mutableListOf()
                fun unknown(): List<*> = emptyList<Any?>()
            }

            fun main() {
                println(typeOf<Session>().arguments.size)
                val members = Session::class.members
                val nested = members.first { it.name == "data" }.returnType.arguments.single()
                println(nested.variance)
                println(nested.type?.isMarkedNullable)
                val star = members.first { it.name == "unknown" }.returnType.arguments.single()
                println(star.type == null && star.variance == null)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "0\nOUT\ntrue\ntrue\n")
        }
    }
}
#endif

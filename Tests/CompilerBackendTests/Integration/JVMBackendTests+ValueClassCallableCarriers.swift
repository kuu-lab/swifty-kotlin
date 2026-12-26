#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func valueClassDefaultCallablesMatchOverloadsAndSuspendABI() throws {
        try withWorkspace { root in
            let parameters = (0...32).map { "p\($0): Int = \($0)" }.joined(separator: ", ")
            let provider = """
            @JvmInline value class A(val value: Int)
            @JvmInline value class B(val value: Int)
            @JvmInline value class Text(val value: String)
            @JvmInline value class Counter(val base: Int) {
                fun A.adjust(\(parameters)): Int = base + value + p0 + p32
                fun B.adjust(\(parameters)): Int = base + value + p0 - p32
                suspend fun A.resolve(extra: Text = Text("default")): Text = Text(extra.value + value + base)
            }
            """
            let (exit, diagnostics) = try compile(provider, root: root, mode: .jvmJar)
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let consumer = """
            suspend fun main() {
                with(Counter(100)) {
                    println(A(2).adjust(p0 = 3))
                    println(B(2).adjust(p0 = 3, p32 = 20))
                    println(A(2).resolve().value)
                }
            }
            """
            try consumer.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let providerJar = root.appendingPathComponent("hello.jar").path
            let consumerJar = root.appendingPathComponent("consumer.jar").path
            let compiled = try jvmTool("kotlinc", ["consumer.kt", "-cp", providerJar, "-d", consumerJar], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let listing = try javap(["-c", "-p", "-classpath", consumerJar, "ConsumerKt"])
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            let multiMaskDescriptor = "(\(String(repeating: "I", count: 37))Ljava/lang/Object;)I"
            #expect(listing.stdout.contains(#"Counter."adjust-mS9AQSA$default":"# + multiMaskDescriptor))
            #expect(listing.stdout.contains(#"Counter."adjust-eUthmng$default":"# + multiMaskDescriptor))
            let suspendDescriptor = "(IILjava/lang/String;Lkotlin/coroutines/Continuation;ILjava/lang/Object;)Ljava/lang/Object;"
            #expect(listing.stdout.contains(#"Counter."resolve-eRwQ0hk$default":"# + suspendDescriptor))

            let classpath = [consumerJar, providerJar, try m11Runtime()].joined(separator: ":")
            let execution = try java(["-cp", classpath, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "137\n85\ndefault2100\n")
        }
    }
}


extension JVMBackendTests {
    @Test
    func valueClassConversionPreservesSourceAndClasspathCarriers() throws {
        try withWorkspace { root in
            let dependency = root.appendingPathComponent("Dependency.kt")
            try """
            package dependency
            @JvmInline value class ExternalCount(val raw: Int)
            """.write(to: dependency, atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let provider = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")

            let runtime = try m11Runtime()
            let (exit, diagnostics) = try compile("""
            import dependency.ExternalCount

            @JvmInline value class LocalText(val raw: String)

            @JvmName("localRoundTrip")
            fun echoLocal(value: LocalText?): LocalText? = value

            @JvmName("externalRoundTrip")
            fun echoExternal(value: ExternalCount): ExternalCount = value
            """, root: root, mode: .jvmClass, classpath: [library.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let classes = root.appendingPathComponent("classes").path
            let inspection = try javap(["-c", "-p", "-s", "-classpath", classes, "HelloKt"])
            try #require(inspection.exitCode == 0, "\(inspection.stderr)")
            let methods = inspection.stdout.components(separatedBy: "\n\n")
            let local = try #require(methods.first { $0.contains("localRoundTrip(java.lang.String);") })
            #expect(local.contains("descriptor: (Ljava/lang/String;)Ljava/lang/String;"))
            #expect(local.contains(#"LocalText."box-impl":(Ljava/lang/String;)LLocalText;"#))
            #expect(local.contains(#"LocalText."unbox-impl":()Ljava/lang/String;"#))
            #expect(local.components(separatedBy: "if_acmp").count == 3)

            let external = try #require(methods.first { $0.contains("externalRoundTrip(int);") })
            #expect(external.contains("descriptor: (I)I"))
            #expect(external.contains(#"dependency/ExternalCount."box-impl":(I)Ldependency/ExternalCount;"#))
            #expect(external.contains(#"dependency/ExternalCount."unbox-impl":()I"#))

            let classpath = [classes, library.path, runtime].joined(separator: ":")
            try """
            public class Consumer {
                public static void main(String[] args) {
                    System.out.println(HelloKt.localRoundTrip("source"));
                    System.out.println(HelloKt.localRoundTrip(null));
                    System.out.println(HelloKt.externalRoundTrip(42));
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            let consumer = try jvmTool("javac", ["-cp", classpath, "Consumer.java"], root: root)
            try #require(consumer.exitCode == 0, "\(consumer.stderr)")
            let execution = try java(["-cp", root.path + ":" + classpath, "Consumer"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "source\nnull\n42\n")
        }
    }
}
#endif

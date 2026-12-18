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
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func valueClassGeneratedSemanticsUseCarrierPolicies(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            @JvmInline value class F(val value: Float)
            @JvmInline value class D(val value: Double)
            @JvmInline value class Items(val value: Array<String>)
            @JvmInline value class Numbers(val value: IntArray)
            @JvmInline value class Custom(val value: Int) {
                override fun toString(): String = "custom(" + value + ")"
            }
            fun main() {
                val negativeFloat: Any = F(-0.0f)
                val negativeDouble: Any = D(-0.0)
                val floatBox: Any = F(1.5f)
                val items: Any = Items(arrayOf("a", "b"))
                val numbers: Any = Numbers(intArrayOf(1, 2))
                val custom: Any = Custom(3)
                println(negativeFloat == F(0.0f))
                println(negativeDouble == D(0.0))
                println(floatBox.hashCode())
                println(items)
                println(items.hashCode())
                println(numbers)
                println(numbers.hashCode())
                println(custom)
            }
            """, expected: "false\nfalse\n1069547520\nItems(value=[a, b])\n4066\nNumbers(value=[1, 2])\n994\ncustom(3)\n", mode: mode, root: root)
        }
    }
}
#endif

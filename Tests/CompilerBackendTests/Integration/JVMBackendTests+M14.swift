#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {


    @Test
    func m14JavaAndKotlinInlineSuspendConsumers() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            import kotlin.coroutines.*
            @JvmInline value class V(val value: Int)
            @JvmInline value class Text(val value: String)
            @JvmInline value class Box<T>(val value: T)
            inline fun apply(v: V = V(21), block: (V) -> V = { it }): V = block(v)
            inline fun guard(v: V, block: (V) -> V): V { try { return block(v) } finally { println("guard") } }
            inline fun <T> identity(v: Box<T>): Box<T> = v
            suspend fun echo(v: V = V(42)): V = v
            suspend fun text(v: Text = Text("default")): Text = v
            suspend fun make(): Text = Text("made")
            suspend fun fromInt(n: Int = 1): Text = Text("number")
            suspend fun <T> generic(v: Box<T>): Box<T> = v
            class Gate {
                var pending: Continuation<Text>? = null
                suspend fun await(v: Text): Text = suspendCoroutine { pending = it }
                fun release(v: Text) { pending!!.resume(v) }
            }
            @JvmName("javaV") suspend fun javaV(v: V): V = v
            @JvmName("javaText") suspend fun javaText(v: Text): Text = v
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try """
            package consumer
            import api.*
            import kotlin.coroutines.*
            fun early(): V { apply(V(7)) { return it }; return V(0) }
            fun guarded(): V { guard(V(8)) { return it }; return V(0) }
            fun main() {
                println(apply()); println(apply(V(20)) { V(it.value + 2) }); println(early()); println(guarded()); println(identity(Box("generic")))
                val gate = Gate()
                val work: suspend () -> Text = {
                    println(echo()); println(echo(V(21))); println(make()); println(fromInt()); println(text()); println(text(Text("some"))); println(generic(Box(42)))
                    val value = gate.await(Text("ignored")); println(value); Text("complete")
                }
                work.startCoroutine(object: Continuation<Text> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Text>) { println(result.getOrThrow()) }
                })
                println("paused"); gate.release(Text("resume"))
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "consumer.ConsumerKt"]).stdout == "V(value=21)\nV(value=22)\nV(value=7)\nguard\nV(value=8)\nBox(value=generic)\nV(value=42)\nV(value=21)\nText(value=made)\nText(value=number)\nText(value=default)\nText(value=some)\nBox(value=42)\npaused\nText(value=resume)\nText(value=complete)\n")
            }
            try """
            public class JavaConsumer {
                public static void main(String[] args) {
                    kotlin.coroutines.Continuation<Object> completion = new kotlin.coroutines.Continuation<Object>() {
                        public kotlin.coroutines.CoroutineContext getContext() { return kotlin.coroutines.EmptyCoroutineContext.INSTANCE; }
                        public void resumeWith(Object result) { throw new AssertionError("Unexpected suspension"); }
                    };
                    Object v = api.HelloKt.javaV(42, completion);
                    Object text = api.HelloKt.javaText("raw", completion);
                    System.out.println(v); System.out.println(v.getClass().getName());
                    System.out.println(text); System.out.println(text.getClass().getName());
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "V(value=42)\napi.V\nraw\njava.lang.String\n")
        }
    }
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func officialKotlinConsumesCapturelessInlineDefaultLambda(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            inline fun apply(x: Int = 21, f: (Int) -> Int = { it }): Int = f(x)
            inline fun <T> choose(x: T, f: (T) -> T = { it }): T = f(x)
            """, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            try """
            import api.*
            fun main() {
                println(apply())
                println(apply(20) { it + 2 })
                println(choose("generic"))
                println(choose("explicit") { "supplied" })
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", artifact + ":" + runtime, "-d", "consumer.jar"], root: root)
            let output = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + artifact + ":" + runtime, "ConsumerKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "21\n22\ngeneric\nsupplied\n")
            #expect(output.stderr.isEmpty)
        }
    }

}
#endif

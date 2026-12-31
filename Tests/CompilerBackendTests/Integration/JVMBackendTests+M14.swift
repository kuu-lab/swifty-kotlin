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

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func officialKotlinConsumesCapturedInlineDefaultLambda(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            package captures
            inline fun captured(x: Int = 21, f: () -> Int = { x }): Int = f()
            inline fun wide(n: Long = 9000000000L, t: String = "value", f: () -> String = { t + n }): String = f()
            class Box(val n: Int) {
                inline fun member(x: Int = 21, f: () -> Int = { n + x }): Int = f()
            }
            inline fun String.receiver(f: () -> String = { this }): String = f()
            """, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            try """
            import captures.*
            fun main() {
                println(captured()); println(captured(42)); println(captured(30) { 100 })
                println(wide()); println(wide(3L, "x")); println(wide(f = { "explicit" }))
                println(Box(4).member()); println(Box(4).member(2)); println(Box(4).member(2) { 8 })
                println("receiver".receiver()); println("receiver".receiver { "explicit" })
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", artifact + ":" + runtime, "-d", "consumer.jar"], root: root)
            let output = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + artifact + ":" + runtime, "ConsumerKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "21\n42\n100\nvalue9000000000\nx3\nexplicit\n25\n6\n8\nreceiver\nexplicit\n")
            #expect(output.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func officialKotlinConsumesCapturedInlineDefaultReceiverLambda(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("""
            package heldreceiver
            inline fun withReceiver(n: Int = 2, f: String.() -> String = { this + n }): String = "x".f()
            inline fun withArgument(n: Int = 2, f: String.(Int) -> String = { this + (n + it) }): String = "x".f(3)
            """, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            try """
            import heldreceiver.*
            fun main() {
                println(withReceiver()); println(withReceiver(4)); println(withReceiver(5) { "explicit-" + this })
                println(withArgument()); println(withArgument(4)); println(withArgument(5) { this + it })
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", artifact + ":" + runtime, "-d", "consumer.jar"], root: root)
            let output = try java(["-Xverify:all", "-cp", root.appendingPathComponent("consumer.jar").path + ":" + artifact + ":" + runtime, "ConsumerKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "x2\nx4\nexplicit-x\nx5\nx7\nx3\n")
            #expect(output.stderr.isEmpty)
        }
    }

    @Test
    func inlineDefaultLambdaConstructorHasAtomicPhysicalShape() throws {
        let input = JVMValue(slot: 0, type: .int)
        let output = JVMValue(slot: 1, type: .reference("kotlin/jvm/functions/Function0", nullable: false))
        let constructor = JVMForeignMethod.constructor(of: "Sample$defaultLambda$1", parameters: [.int])
        var function = JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: [input.type, output.type], result: .unit),
            isPrivate: false, locals: [input, output], parameterCount: 2,
            instructions: [], parameterNames: [], isInternal: false
        )
        function.isInline = true
        let instruction = JVMInstruction.inlineDefaultLambdaConstruction(constructor, captures: [input], destination: output)
        let emitter = JVMMethodEmitter(function: function, owner: "Sample", pool: JVMConstantPool())
        try emitter.emit(instruction)
        let code = Array(emitter.assembler.code.data)
        try #require(code.count == 11)
        #expect([code[0], code[3], code[4], code[5], code[6], code[9], code[10]]
            == [0xBB, 0x59, 0x15, 0, 0xB7, 0x3A, 1])

        let wrongInput = JVMValue(slot: 0, type: .long)
        let wrongOutput = JVMValue(slot: 2, type: output.type)
        let invalid: [JVMInstruction] = [
            .inlineDefaultLambdaConstruction(constructor, captures: [], destination: output),
            .inlineDefaultLambdaConstruction(constructor, captures: [wrongInput], destination: output),
            .inlineDefaultLambdaConstruction(constructor, captures: [input], destination: wrongOutput),
            .inlineDefaultLambdaConstruction(
                JVMForeignMethod.constructor(of: "Sample$defaultLambda$2", parameters: [output.type]),
                captures: [output], destination: output
            )
        ]
        for entry in invalid {
            let rejected = JVMMethodEmitter(function: function, owner: "Sample", pool: JVMConstantPool())
            #expect(throws: JVMEmissionError.self) { try rejected.emit(entry) }
            #expect(rejected.assembler.code.data.isEmpty)
        }
        function.isInline = false
        let rejected = JVMMethodEmitter(function: function, owner: "Sample", pool: JVMConstantPool())
        #expect(throws: JVMEmissionError.self) { try rejected.emit(instruction) }
        #expect(rejected.assembler.code.data.isEmpty)
    }

}
#endif

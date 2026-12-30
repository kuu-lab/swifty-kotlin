#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func reifiedReferenceSuperclassPreservesDisplayNameAndAdaptation() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.reflect.KFunction

            inline fun <reified T> typeName(value: T): String = T::class.simpleName ?: "unknown"
            inline fun <reified T> T.receiverName(): String = typeName(this)
            inline fun <reified T> `name$unsigned$tail`(value: T): String = typeName(value)
            class Holder(val n: Int) {
                inline fun <reified T> label(value: T): String = typeName(value) + ":" + n.toString()
            }
            suspend fun main() {
                val stringName: (String) -> String = ::typeName
                val nullableName: (String?) -> String = ::typeName
                val holder = Holder(3)
                val bound: (String) -> String = holder::label
                val unbound: (Holder, String) -> String = Holder::label
                val receiverBound = "receiver"::receiverName
                val receiverUnbound: (String) -> String = String::receiverName
                val unusual: (Int) -> String = ::`name$unsigned$tail`
                val discard: (String) -> Unit = ::typeName
                val suspended: suspend (String) -> String = ::typeName
                println(stringName("a"))
                println(nullableName(null))
                println(bound("b"))
                println(unbound(holder, "c"))
                println(receiverBound())
                println(receiverUnbound("d"))
                println(unusual(1))
                println((unusual as KFunction<*>).name)
                discard("discarded")
                println(suspended("s"))
            }
            """
            let runtime = try m11Runtime()
            try source.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let stock = try jvmTool("kotlinc", ["Oracle.kt", "-d", "oracle.jar"], root: root)
            try #require(stock.exitCode == 0, "\(stock.stderr)")
            let oracle = try java(["-Xverify:all", "-cp", root.appendingPathComponent("oracle.jar").path + ":" + runtime, "OracleKt"])
            try #require(oracle.exitCode == 0, "\(oracle.stderr)")
            #expect(oracle.stdout == "String\nString\nString:3\nString:3\nString\nString\nInt\nname$unsigned$tail\nString\n")
            for mode in [EmitMode.jvmClass, .jvmJar] {
                try assertJVMOutputInWorkspace(
                    source, root: root, expected: oracle.stdout, mode: mode,
                    classpath: runtime.components(separatedBy: ":"), runtimeClasspath: runtime.components(separatedBy: ":"),
                    useJarLauncher: false, javaOptions: ["-Xverify:all"]
                )
            }
        }
    }

    @Test
    func primitiveJavaClassUsesStaticKotlinTypeAndEvaluatesReceiver() throws {
        let source = """
        fun <T:Any> generic(t:T) = t.javaClass.name
        inline fun <T:Any> genericInline(t:T) = t.javaClass.name
        inline fun <reified T:Any> genericReified(t:T) = t.javaClass.name
        fun Int.implicitPrimitive() = javaClass.name
        fun <T:Any> T.implicitGeneric() = javaClass.name
        class Shadow { val javaClass = "shadow" }
        var count=0
        fun effect():Int { count+=1; return 3 }
        fun main() {
         println(1.javaClass.name)
         println(1L.javaClass.name)
         println(1.toByte().javaClass.name)
         println(1.toShort().javaClass.name)
         println(1.0.javaClass.name)
         println(1f.javaClass.name)
         println(true.javaClass.name)
         println('x'.javaClass.name)
         println(1u.javaClass.name)
         println(Unit.javaClass.name)
         val box:Any = 1
         println(box.javaClass.name)
         val nullable:Int?=1
         println(nullable?.javaClass?.name)
         println(generic(1))
         println(genericInline(1))
         println(genericReified(1))
         println(1.implicitPrimitive())
         println(1.implicitGeneric())
         println(effect().javaClass.name+":"+count)
         println(Shadow().javaClass)
        }
        """
        let runtime = try m11Runtime().components(separatedBy: ":")
        try assertJVMOutput(
            source,
            expected: "int\nlong\nbyte\nshort\ndouble\nfloat\nboolean\nchar\nkotlin.UInt\nkotlin.Unit\njava.lang.Integer\njava.lang.Integer\njava.lang.Integer\njava.lang.Integer\njava.lang.Integer\nint\njava.lang.Integer\nint:1\nshadow\n",
            mode: .jvmJar,
            classpath: runtime, runtimeClasspath: runtime, useJarLauncher: false
        )
    }

    @Test
    func m15OfficialKotlinConsumesReifiedAndInlineSuspend() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            import kotlin.coroutines.*
            inline fun <reified T> test(v: Any?): Boolean = v is T
            inline fun <reified T> cast(v: Any?): T = v as T
            inline fun <reified T> safe(v: Any?): T? = v as? T
            inline fun <reified T: Any> klass(): kotlin.reflect.KClass<T> = T::class
            inline fun <reified T> array(n: Int): Array<T?> = arrayOfNulls<T>(n)
            inline fun <reified U> forward(v: Any?): Boolean = test<U>(v)
            inline fun <reified U> arrayTest(v: Any?): Boolean = test<Array<U>>(v)
            class Gate {
                var pending: Continuation<Int>? = null
                suspend fun await(): Int = suspendCoroutine { pending = it }
                fun release(n: Int) { pending!!.resume(n) }
            }
            inline fun <reified T> predicate(): (Any?) -> Boolean = { it is T }
            inline fun <reified T> factory(): (Int) -> Array<T?> = { arrayOfNulls<T>(it) }
            @JvmInline value class Text(val value: String)
            suspend fun text(): Text = Text("value")
            inline suspend fun inlineText(): Text = text()
            suspend fun maybeText(missing: Boolean = false): Text? = if (missing) null else Text("maybe")
            inline suspend fun inlineMaybe(missing: Boolean = false): Text? = maybeText(missing)
            suspend fun delayedTextValue(gate: Gate): Text = Text(if (gate.await() == 23) "23" else "wrong")
            inline suspend fun delayedText(gate: Gate): Text = delayedTextValue(gate)
            suspend fun delayedMaybeValue(gate: Gate): Text? = if (gate.await() == 0) null else Text("maybe")
            inline suspend fun delayedMaybe(gate: Gate): Text? = delayedMaybeValue(gate)
            inline suspend fun <reified T> typed(v: Any?, gate: Gate): Boolean { gate.await(); return v is T }
            suspend fun immediate(n: Int): Int = n
            inline suspend fun plus(n: Int = 20): Int = immediate(n) + 2
            inline suspend fun awaitPlus(gate: Gate, n: Int = 2): Int = gate.await() + n
            inline suspend fun guarded(block: () -> Int): Int { try { return block() } finally { println("guard") } }
            inline suspend fun <reified T> check(v: Any?, block: () -> Int): Int {
                val n = block(); return if (v is T) n else 0
            }
            """, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try """
            package consumer
            import api.*
            import kotlin.coroutines.*
            suspend fun early(): Int { guarded { return 7 }; return 0 }
            fun main() {
                println(test<Int>(1)); println(test<String>(1)); println(test<Int?>(null)); println(test<Int>(null))
                println(cast<String>("cast")); println(safe<String>(1)); println(klass<Int>().java.name)
                println(array<String>(2).javaClass.name); println(array<Int>(1).javaClass.name)
                println(forward<String>("yes")); println(arrayTest<String>(arrayOf("yes")))
                println(predicate<Int>()(1)); println(predicate<String?>()(null)); println(factory<String>()(1).javaClass.name)
                val gate = Gate()
                val work: suspend () -> Int = { println(inlineText().value); println(inlineMaybe()?.value); println(inlineMaybe(true)); println(plus()); println(early()); check<String>("yes") { guarded { gate.await() } } }
                work.startCoroutine(object: Continuation<Int> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
                })
                println("paused"); gate.release(42)
                val more: suspend () -> String = {
                    val v = delayedText(gate); val yes = typed<String>("yes", gate)
                    println(delayedMaybe(gate)?.value); println(delayedMaybe(gate))
                    if (yes) v.value else "wrong"
                }
                more.startCoroutine(object: Continuation<String> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
                })
                gate.release(23); gate.release(1); gate.release(2); gate.release(0)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "consumer.ConsumerKt"]).stdout == "true\nfalse\ntrue\nfalse\ncast\nnull\njava.lang.Integer\n[Ljava.lang.String;\n[Ljava.lang.Integer;\ntrue\ntrue\ntrue\ntrue\n[Ljava.lang.String;\nvalue\nmaybe\nnull\n22\nguard\n7\npaused\nguard\n42\nmaybe\nnull\n23\n")
            }
            try """
            import api.*;
            import kotlin.coroutines.*;
            public class JavaConsumer {
                public static void main(String[] args) {
                    Continuation<Integer> sink = new Continuation<Integer>() {
                        public CoroutineContext getContext() { return EmptyCoroutineContext.INSTANCE; }
                        public void resumeWith(Object result) { kotlin.ResultKt.throwOnFailure(result); System.out.println(result); }
                    };
                    System.out.println(HelloKt.plus(5, sink));
                    Gate gate = new Gate();
                    Object result = HelloKt.awaitPlus(gate, 2, sink);
                    System.out.println(result == kotlin.coroutines.intrinsics.IntrinsicsKt.getCOROUTINE_SUSPENDED());
                    gate.release(40);
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "7\ntrue\n42\n")
            let bytecode = try jvmTool("javap", ["-p", "-c", "-cp", jar, "api.HelloKt"], root: root).stdout
            #expect(bytecode.contains("$$forInline")); #expect(bytecode.contains("reifiedOperationMarker")); #expect(bytecode.contains("InlineMarker.mark"))
        }
    }
    @Test(arguments: [
        "fun <reified T> f(v: Any): Boolean = v is T; fun main() {}",
        "fun <T> f(v: Any): Boolean = v is T; fun main() {}",
        "inline fun <reified T> f(): String = T::class.java.name; fun <U> g(): String = f<U>(); fun main() {}"
    ])
    func m15InvalidReifiedProgramsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

}
#endif

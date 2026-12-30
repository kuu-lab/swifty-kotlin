#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func m16OfficialKotlinRegeneratesAnonymousReifiedReferenceAllocations(mode: EmitMode) throws {
        try withWorkspace { root in
            let library = try compile("""
            package api
            inline fun <reified T> cast(v: Any?): T = v as T
            interface Probe<T> { fun reference(): (Any?) -> T }
            inline fun <reified T> probe(): Probe<T> = object: Probe<T> {
                override fun reference(): (Any?) -> T = ::cast
            }
            """, root: root, mode: mode)
            try #require(library.0 == 0, "\(library.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            try """
            import api.*
            fun main() {
                println(probe<String>().reference()("yes"))
                println(probe<Int?>().reference()(null))
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", artifact + ":" + runtime, "-d", "consumer.jar"], root: root)
            let classpath = root.appendingPathComponent("consumer.jar").path + ":" + artifact + ":" + runtime
            let executed = try java(["-cp", classpath, "ConsumerKt"])
            #expect(executed.stdout == "yes\nnull\n")
            #expect(executed.stderr.isEmpty)
        }
    }

    @Test
    func m16ReifiedJavaClassMappingAcceptsNullableTypeArguments() throws {
        let source = """
        inline fun <reified T> direct(): String = T::class.java.name
        inline fun <reified T> local(): String {
            val klass = T::class
            return klass.java.name
        }
        inline fun <reified T : Any> bounded(): String = T::class.java.name
        fun main() {
            println(direct<Int?>())
            println(local<String?>())
            println(bounded<Int>())
            println(Int::class.java.name)
        }
        """
        for mode: EmitMode in [.jvmClass, .jvmJar] {
            try withWorkspace { root in
                try runM11(source, expected: "java.lang.Integer\njava.lang.String\njava.lang.Integer\nint\n", mode: mode, root: root)
            }
        }
    }

    @Test(arguments: [
        ("inline fun <reified T> invalid(): String? = T::class.javaPrimitiveType?.name", "javaPrimitiveType"),
        ("inline fun <reified T> invalid(): String = T::class.javaObjectType.name", "javaObjectType"),
        ("""
        import kotlin.reflect.KClass
        val <R : Any> KClass<R>.probe: String get() = "yes"
        inline fun <reified T> invalid(): String = T::class.probe
        """, "probe"),
    ])
    func m16ReifiedJavaClassMappingDoesNotRelaxOtherBounds(source: String, member: String) throws {
        try assertJVMDiagnostics(source, code: "KSWIFTK-SEMA-0024", messageContains: member, expectedExitCode: 1)
    }

    @Test
    func m16OfficialKotlinConsumesReferencesAndAnonymousCaptures() throws {
        try withWorkspace { root in
            let compiled = try compile("""
            package api
            import kotlin.coroutines.*
            inline fun <reified T> cast(v: Any?): T = v as T
            inline fun <reified U> reference(): (Any?) -> U = ::cast
            inline fun <reified T> identity(v: T): T = v
            inline fun <reified T> defaultName(sample: T, klass: kotlin.reflect.KClass<*> = T::class): String? = klass.simpleName
            inline fun <reified U> defaultFactory(): (U) -> String? = ::defaultName
            interface Plain { fun value(): Int }
            inline fun <reified T> plain(): Plain = object: Plain { override fun value(): Int = 42 }
            fun javaReference(): (Any?) -> String = reference<String>()
            fun javaProbe(): Probe<Int> = probe<Int>()
            interface Probe<T> {
                val name: String
                fun matches(v: Any?): Boolean
                fun array(n: Int): Array<T?>
                fun reference(): (Any?) -> T
                fun nested(): (Any?) -> Boolean
            }
            open class Base(val klass: Class<*>)
            inline fun <reified T> probe(): Probe<T> = object: Base(T::class.java), Probe<T> {
                override val name = klass.name
                override fun matches(v: Any?): Boolean = v is T
                override fun array(n: Int): Array<T?> = arrayOfNulls<T>(n)
                override fun reference(): (Any?) -> T = ::cast
                override fun nested(): (Any?) -> Boolean = { it is T }
            }
            class Gate {
                var pending: Continuation<Int>? = null
                suspend fun await(): Int = suspendCoroutine { pending = it }
                fun release(n: Int) { pending!!.resume(n) }
            }
            inline suspend fun <reified T> checked(v: T, gate: Gate): T { gate.await(); return v as T }
            inline fun <reified T> suspended(): suspend (T, Gate) -> T = ::checked
            interface Async { suspend fun matches(v: Any?, gate: Gate): Boolean }
            inline fun <reified T> async(): Async = object: Async {
                override suspend fun matches(v: Any?, gate: Gate): Boolean { gate.await(); return v is T }
            }
            """, root: root, mode: .jvmJar)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try """
            package consumer
            import api.*
            import kotlin.coroutines.*
            import kotlin.reflect.*
            fun main() {
                val a = reference<String>(); val b = reference<Int?>()
                println(a("yes")); println(b(null))
                val r = a as KFunction<*>
                println(r.name); println(r.isInline); println(r.typeParameters.single().isReified)
                try { r.call("yes") } catch (e: java.lang.reflect.InvocationTargetException) { println(e.cause is UnsupportedOperationException) }
                val id: (String) -> String = ::identity
                println((id as KFunction<*>).call("reflect"))
                println(defaultFactory<String>()("x")); println(plain<Int>().value()); println(plain<Int>().javaClass == plain<Int>().javaClass)
                val p = probe<Int>(); val q = probe<String?>()
                println(p.name); println(q.name); println(p.matches(1)); println(q.matches(null))
                println(p.array(2).javaClass.name); println(q.array(2).javaClass.name)
                println(p.reference()(8)); println(q.reference()(null)); println(q.nested()(null))
                println(p.javaClass == probe<Int>().javaClass)
                val gate = Gate()
                val work: suspend () -> String = {
                    val f = suspended<String>(); println(f("resumed", gate))
                    println(async<String?>().matches(null, gate)); "done"
                }
                work.startCoroutine(object: Continuation<String> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
                })
                println("paused"); gate.release(1); gate.release(2)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "consumer.ConsumerKt"]).stdout == "yes\nnull\ncast\ntrue\ntrue\ntrue\nreflect\nString\n42\nfalse\njava.lang.Integer\njava.lang.String\ntrue\ntrue\n[Ljava.lang.Integer;\n[Ljava.lang.String;\n8\nnull\ntrue\nfalse\npaused\nresumed\ntrue\ndone\n")
            }
            try """
            import api.*;
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(HelloKt.javaReference().invoke("java"));
                    System.out.println(HelloKt.javaProbe().matches(1));
                    System.out.println(HelloKt.javaProbe().getName());
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "java\ntrue\njava.lang.Integer\n")
        }
    }

    @Test
    func m16AnonymousLazyCapturesReifiedType() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            // Kotlin 2.4.20 leaves an unresolved marker in this nested lazy
            // lambda. Pin the candidate's runtime result independently.
            let compiled = try compile("""
            interface Names { val name: String }
            inline fun <reified T> names(): Names = object: Names {
                override val name by lazy { T::class.java.name }
            }
            fun main() {
                val a = names<Array<Int>>(); val b = names<String?>()
                println(a.name); println(a.name); println(b.name)
            }
            """, root: root, mode: .jvmClass)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let runtime = try m11Runtime(), artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            for cp in [artifact + ":" + runtime, runtime + ":" + artifact] {
                #expect(try java(["-cp", cp, "HelloKt"]).stdout == "[Ljava.lang.Integer;\n[Ljava.lang.Integer;\njava.lang.String\n")
            }
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func m16OfficialKotlinRegeneratesEscapingContinuationOwners(mode: EmitMode) throws {
        try withWorkspace { root in
            let library = try compile("""
            package api
            import kotlin.coroutines.*
            class Gate {
                var pending: Continuation<Int>? = null
                suspend fun await(): Int = suspendCoroutine { pending = it }
                fun release(n: Int) { pending!!.resume(n) }
            }
            interface Async {
                suspend fun matches(v: Any?, gate: Gate): Boolean
                suspend fun matches(v: Any?, gate: Gate, marker: Int): Boolean
            }
            inline fun <reified T> async(): Async = object: Async {
                override suspend fun matches(v: Any?, gate: Gate): Boolean { gate.await(); return v is T }
                override suspend fun matches(v: Any?, gate: Gate, marker: Int): Boolean { gate.await(); return marker == 7 && v is T }
            }
            """, root: root, mode: mode)
            try #require(library.0 == 0, "\(library.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            try """
            import api.*
            import kotlin.coroutines.*
            fun main() {
                val gate = Gate()
                val work: suspend () -> String = {
                    val probe = async<String?>()
                    println(probe.matches(null, gate))
                    println(probe.matches("x", gate, 7))
                    "done"
                }
                work.startCoroutine(object: Continuation<String> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
                })
                println("paused")
                gate.release(1)
                println("again")
                gate.release(2)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", artifact + ":" + runtime, "-d", "consumer.jar"], root: root)
            let consumer = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + artifact + ":" + runtime, "ConsumerKt"])
            #expect(consumer.stdout == "paused\ntrue\nagain\ntrue\ndone\n")
            #expect(consumer.stderr.isEmpty)

            let entries: [String]
            if mode == .jvmJar {
                entries = try jvmTool("jar", ["tf", artifact], root: root).stdout.components(separatedBy: .newlines)
            } else {
                let enumerator = try #require(FileManager.default.enumerator(atPath: artifact))
                entries = enumerator.allObjects.compactMap { $0 as? String }
            }
            let stateNames = entries.filter { $0.hasPrefix("api/HelloKt$async$1$matches$") && $0.hasSuffix(".class") }
                .map { String($0.dropLast(6)).replacingOccurrences(of: "/", with: ".") }.sorted()
            try #require(stateNames.count == 2)
            try """
            import java.lang.reflect.*;
            import java.util.*;
            public class StateMetadata {
                public static void main(String[] args) throws Exception {
                    Set<Integer> parameterCounts = new TreeSet<>();
                    for (String name : args) {
                        Class<?> state = Class.forName(name);
                        Method enclosing = state.getEnclosingMethod();
                        if (!state.isAnonymousClass() || Modifier.isPublic(state.getModifiers())
                            || enclosing == null || !enclosing.getName().equals("matches")
                            || !enclosing.getDeclaringClass().getName().equals("api.HelloKt$async$1")
                            || state.getDeclaredField("v0").getType() != enclosing.getDeclaringClass()) {
                            throw new AssertionError(name);
                        }
                        parameterCounts.add(enclosing.getParameterCount());
                    }
                    System.out.println(parameterCounts);
                }
            }
            """.write(to: root.appendingPathComponent("StateMetadata.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["StateMetadata.java"], root: root)
            let reflection = try java(["-cp", root.path + ":" + artifact + ":" + runtime, "StateMetadata"] + stateNames)
            #expect(reflection.stdout == "[3, 4]\n")
            #expect(reflection.stderr.isEmpty)
        }
    }

    @Test
    func m16ReferenceCaptureLimitIncludesConstructorReceiver() throws {
        let count = 127
        let typeNames = (0..<count).map { "T\($0)" }, outerNames = (0..<count).map { "U\($0)" }
        let parameters = typeNames.map { "reified " + $0 }.joined(separator: ", ")
        let outerParameters = outerNames.map { "reified " + $0 }.joined(separator: ", ")
        let body = typeNames.map { $0 + "::class" }.joined(separator: "; ")
        let source = """
        class Packed<\(typeNames.joined(separator: ", "))>
        class Owner {
            inline fun <\(parameters)> value(): Packed<\(typeNames.joined(separator: ", "))> { \(body); return Packed() }
        }
        inline fun <\(outerParameters)> reference(owner: Owner): () -> Packed<\(outerNames.joined(separator: ", "))> = owner::value
        """
        try assertJVMDiagnostics(source, code: "KSWIFTK-JVM-0001", messageContains: "reference parameter slot limit", expectedExitCode: 1, preserveExistingOutput: true, mode: .jvmJar)
    }

}
#endif

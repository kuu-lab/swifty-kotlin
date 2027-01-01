#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func mutableMemberExtensionsPreserveBothReceiversAndTheSetterValue() throws {
        try withWorkspace { root in
            let consumer = """
            package setterprobe

            import kotlin.reflect.KMutableProperty2

            fun assign(p: KMutableProperty2<Any?, Any?, Any?>, host: Any?, target: Any?, value: Any?) {
                p.set(host, target, value)
            }

            fun read(p: KMutableProperty2<Any?, Any?, Any?>, host: Any?, target: Any?): Any? = p.get(host, target)
            fun setter(p: KMutableProperty2<Any?, Any?, Any?>): KMutableProperty2.Setter<Any?, Any?, Any?> = p.setter
            fun asFunction(p: KMutableProperty2<Any?, Any?, Any?>): (Any?, Any?, Any?) -> Unit = p.setter
            fun invokeSetter(s: KMutableProperty2.Setter<Any?, Any?, Any?>, host: Any?, target: Any?, value: Any?) {
                s(host, target, value)
            }
            """
            let driver = """
            import setterprobe.*
            import kotlin.jvm.internal.MutablePropertyReference2Impl
            import kotlin.reflect.KMutableProperty2
            import kotlin.reflect.KProperty2

            class Payload
            class Target {
                var content: Payload? = null
                var count = 0
            }
            class Host {
                var last: Target? = null
                var writes = 0
                var Target.slot: Payload?
                    get() = content
                    set(value) { last = this; writes++; content = value }
                @set:JvmName("writeQuantity")
                var Target.units: Int
                    get() = count
                    set(value) { count = value }
                val Target.readOnly: Payload? get() = content
            }

            var top = 0

            @Suppress("UNCHECKED_CAST")
            fun main() {
                val host = Host()
                val other = Host()
                val a = Target()
                val b = Target()
                val first = Payload()
                val second = Payload()
                val p = Host::class.members.single { it.name == "slot" } as KMutableProperty2<Any?, Any?, Any?>
                val s = setter(p)
                assign(p, host, a, first)
                println(host.last === a && read(p, host, a) === first && other.writes == 0)
                invokeSetter(s, other, b, second)
                println(other.last === b && p.getter(other, b) === second && a.content === first)
                asFunction(p)(host, a, null)
                println(a.content == null && host.writes == 2 && other.writes == 1)
                s.call(host, a, second)
                println(a.content === second)
                val parameters = s.parameters
                println(s.property === p && parameters[0].kind == kotlin.reflect.KParameter.Kind.INSTANCE &&
                    parameters[1].kind == kotlin.reflect.KParameter.Kind.EXTENSION_RECEIVER &&
                    parameters[2].kind == kotlin.reflect.KParameter.Kind.VALUE && parameters[2].type == p.returnType)
                try { s.callBy(mapOf(parameters[0] to host, parameters[1] to a)); println(false) }
                catch (failure: IllegalArgumentException) { println(a.content === second) }
                s.callBy(mapOf(parameters[2] to null, parameters[0] to other, parameters[1] to b))
                println(b.content == null && other.writes == 2)
                val explicit = MutablePropertyReference2Impl(Host::class.java, "slot", "getSlot(LTarget;)LPayload;", 0)
                explicit.set(host, a, first)
                println(explicit.get(host, a) === first)
                val units = Host::class.members.single { it.name == "units" } as KMutableProperty2<Any?, Any?, Any?>
                assign(units, host, b, 42)
                println(read(units, host, b))
                val immutable = Host::class.members.single { it.name == "readOnly" }
                println(immutable is KProperty2<*, *, *> && immutable !is KMutableProperty2<*, *, *>)
                try { assign(p, a, host, first); println(false) } catch (failure: IllegalArgumentException) { println(true) }
                try { assign(p, host, host, first); println(false) } catch (failure: IllegalArgumentException) { println(true) }
                Host::writes.set(host, 17)
                ::top.set(23)
                println(host.writes + top)
            }
            """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("wrapper.jar")
            let oracle = root.appendingPathComponent("oracle")
            let wrapper = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(wrapper.exitCode == 0, "\(wrapper.stderr)")
            let fixture = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(fixture.exitCode == 0, "\(fixture.stderr)")

            func run(_ app: URL, _ runtime: String) throws -> String {
                let cp = [app.path, oracle.path, runtime].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                try #require(result.exitCode == 0, "\(result.stderr)")
                return result.stdout
            }
            let expected = try run(reference, m11Runtime())
            #expect(expected == "true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n42\ntrue\ntrue\ntrue\n40\n")
            let own = try ownStdlibLibrary()
            #expect(try run(reference, own.path) == expected)
            let listing = try jvmTool("javap", [
                "-classpath", own.path, "-s", "-p", "kotlin.reflect.KMutableProperty2",
                "kotlin.reflect.KMutableProperty2$Setter", "kotlin.jvm.internal.MutablePropertyReference2Impl",
            ], root: root)
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            #expect(listing.stdout.contains("descriptor: (Ljava/lang/Object;Ljava/lang/Object;Ljava/lang/Object;)V"))
            #expect(listing.stdout.contains("descriptor: ()Lkotlin/reflect/KMutableProperty2$Setter;"))
            #expect(listing.stdout.contains("kotlin.jvm.functions.Function3"))
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let (app, status, diagnostics) = try m22Build(
                    root: root, sources: [("Consumer.kt", consumer)],
                    name: mode == .jvmClass ? "classes" : "consumer.jar", mode: mode,
                    classpath: mode == .jvmClass ? [] : [own.path]
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                #expect(try run(app, own.path) == expected)
                let calls = try jvmTool("javap", ["-classpath", app.path, "-p", "-c", "setterprobe.ConsumerKt"], root: root)
                try #require(calls.exitCode == 0, "\(calls.stderr)")
                #expect(calls.stdout.contains("KMutableProperty2.set:(Ljava/lang/Object;Ljava/lang/Object;Ljava/lang/Object;)V"))
                #expect(calls.stdout.contains("KMutableProperty2.getSetter:()Lkotlin/reflect/KMutableProperty2$Setter;"))
            }
        }
    }
}
#endif

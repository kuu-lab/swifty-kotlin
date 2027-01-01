#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private func exposeDelegateFields(in file: URL, names: Set<String>) throws {
        var bytes = try [UInt8](Data(contentsOf: file))
        let (pool, end) = try JVMRawConstantPool.parse(bytes, at: 8)
        var reader = JVMClassReader(bytes: bytes)
        reader.offset = end
        try reader.skip(6)
        let interfaces = Int(try reader.u2())
        try reader.skip(interfaces * 2)
        var remaining = names
        for _ in 0 ..< (try reader.u2()) {
            let offset = reader.offset
            let flags = try reader.u2()
            let name = try #require(pool.utf8(Int(try reader.u2())))
            if remaining.remove(name) != nil {
                try #require(flags & 7 == 2)
                bytes[offset + 1] = (bytes[offset + 1] & ~2) | 1
            }
            try reader.skip(2)
            for _ in 0 ..< (try reader.u2()) {
                try reader.skip(2)
                let size = Int(try reader.u4())
                try reader.skip(size)
            }
        }
        try #require(remaining.isEmpty)
        try Data(bytes).write(to: file)
    }

    @Test
    func oneReceiverDelegatesPreserveIdentityAndVisibility() throws {
        try withWorkspace { root in
            let consumer = """
            package delegateprobe

            import kotlin.reflect.KMutableProperty1
            import kotlin.reflect.KProperty0
            import kotlin.reflect.KProperty1
            import kotlin.reflect.KProperty2

            fun read(reference: KProperty1<Any?, Any?>, receiver: Any?): Any? = reference.getDelegate(receiver)
            fun mutable(reference: KMutableProperty1<Any?, Any?>, receiver: Any?): Any? = reference.getDelegate(receiver)
            fun zero(reference: KProperty0<Any?>): Any? = reference.getDelegate()
            fun two(reference: KProperty2<Any?, Any?, Any?>, first: Any?, second: Any?): Any? = reference.getDelegate(first, second)
            class Nominal {
                fun getDelegate(receiver: Any?): Any? = receiver
            }
            fun namesake(value: Nominal, receiver: Any?): Any? = value.getDelegate(receiver)
            """
            let driver = #"""
            import delegateprobe.*
            import kotlin.jvm.internal.PropertyReference2Impl
            import kotlin.reflect.KMutableProperty1
            import kotlin.reflect.KProperty
            import kotlin.reflect.KProperty1

            class Token {
                operator fun getValue(owner: Any?, property: KProperty<*>): Int = 7
                operator fun setValue(owner: Any?, property: KProperty<*>, value: Int) {}
            }

            class Host {
                val readValue by Token()
                var writeValue by Token()
                val hidden by Token()
                val ordinary = 7
                val String.member: String get() = this
            }

            val String.extensionValue by Token()

            @Suppress("UNCHECKED_CAST")
            fun main() {
                val host = Host()
                val other = Host()
                val r = Host::readValue as KProperty1<Any?, Any?>
                val m = Host::writeValue as KMutableProperty1<Any?, Any?>
                val e = String::extensionValue as KProperty1<Any?, Any?>
                println(read(r, host) === Host::class.java.getField("readValue\$delegate").get(host))
                println(read(r, host) !== read(r, other))
                println(mutable(m, host) === Host::class.java.getField("writeValue\$delegate").get(host))
                println(read(m, host) === mutable(m, host))
                println(read(e, "a") === Class.forName("OracleKt").getField("extensionValue\$delegate").get(null))
                println(read(e, "a") === read(e, "b"))
                println(read(Host::ordinary as KProperty1<Any?, Any?>, host))
                try { println(read(Host::hidden as KProperty1<Any?, Any?>, host)) }
                catch (failure: Throwable) { println(failure.javaClass.name) }
                println(namesake(Nominal(), host) === host)
                println(zero(host::ordinary))
                val member = PropertyReference2Impl(Host::class.java, "member", "getMember(Ljava/lang/String;)Ljava/lang/String;", 0)
                println(two(member, host, "member"))
            }
            """#
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try driver.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("wrapper.jar")
            let oracle = root.appendingPathComponent("oracle")
            let wrapper = try jvmTool("kotlinc", ["Consumer.kt", "-d", reference.path], root: root)
            try #require(wrapper.exitCode == 0, "\(wrapper.stderr)")
            let fixture = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", oracle.path], root: root)
            try #require(fixture.exitCode == 0, "\(fixture.stderr)")
            try exposeDelegateFields(in: oracle.appendingPathComponent("Host.class"), names: ["readValue$delegate", "writeValue$delegate"])
            try exposeDelegateFields(in: oracle.appendingPathComponent("OracleKt.class"), names: ["extensionValue$delegate"])

            func run(_ wrapper: URL, _ runtime: String) throws -> String {
                let cp = [wrapper.path, oracle.path, runtime].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                try #require(result.exitCode == 0, "\(result.stderr)")
                return result.stdout
            }
            let expected = try run(reference, m11Runtime())
            #expect(expected == "true\ntrue\ntrue\ntrue\ntrue\ntrue\nnull\nkotlin.reflect.full.IllegalPropertyDelegateAccessException\ntrue\nnull\nnull\n")
            let own = try ownStdlibLibrary()
            #expect(try run(reference, own.path) == expected)
            for type in ["kotlin.reflect.KProperty1", "kotlin.jvm.internal.PropertyReference1", "kotlin.jvm.internal.MutablePropertyReference1"] {
                let listing = try jvmTool("javap", ["-classpath", own.path, "-p", "-s", type], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                let method = try #require(listing.stdout.components(separatedBy: " getDelegate(").dropFirst().first)
                #expect(method.components(separatedBy: "\n\n").first?.contains("descriptor: (Ljava/lang/Object;)Ljava/lang/Object;") == true)
            }
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let (app, status, diagnostics) = try m22Build(
                    root: root, sources: [("Consumer.kt", consumer)],
                    name: mode == .jvmClass ? "classes" : "consumer.jar", mode: mode,
                    classpath: mode == .jvmClass ? [] : [own.path]
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                #expect(try run(app, own.path) == expected)
            }
        }
    }
}
#endif

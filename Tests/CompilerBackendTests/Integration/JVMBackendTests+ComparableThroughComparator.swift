#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func immutableComparablePrimitiveBoxesUseDirectComparison(mode: EmitMode) throws {
        try assertJVM("""
        class Custom : Comparable<Byte> { override fun compareTo(other: Byte): Int = -77 }
        fun <T : Comparable<T>> generic(a: T, b: T) = a.compareTo(b)
        fun unknown(): Comparable<Byte> { print("U"); return (-128).toByte() }
        fun source(): Byte { print("S"); return (-128).toByte() }
        fun argument(): Byte { print("A"); return 127.toByte() }
        fun receiver(): Comparable<Byte> { print("R"); return Custom() }
        fun main() {
            val byte: Comparable<Byte> = source()
            val short: Comparable<Short> = 32767.toShort()
            println(byte.compareTo(argument())); println(short.compareTo((-32768).toShort()))
            println(generic((-128).toByte(), 127.toByte()))
            var mutable: Comparable<Byte> = (-128).toByte()
            println(mutable.compareTo(127.toByte())); mutable = Custom()
            println(mutable.compareTo(127.toByte()))
            val value: Comparable<Byte> = unknown()
            println(value.compareTo(127.toByte()))
            val custom: Comparable<Byte> = Custom()
            println(custom.compareTo(127.toByte()))
            val captured: Comparable<Byte> = (-128).toByte()
            val closure: () -> Int = { captured.compareTo(127.toByte()) }
            println(closure())
            println(receiver().compareTo(argument()))
        }
        """, "SA-1\n1\n-255\n-255\n-77\nU-255\n-77\n-255\nRA-77\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test
    func comparableCoerceInLinksKotlinAndJvmCallers() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            fun precompiled(): String = "b".coerceIn("c", null)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.precompiled
            data class Rank(val value: Int) : Comparable<Rank> {
                override fun compareTo(other: Rank): Int = value.compareTo(other.value)
            }
            fun main() {
                println(precompiled())
                println(Rank(1).coerceIn(Rank(2), Rank(4)).value)
                println(Rank(3).coerceIn(null, null).value)
                println(Rank(5).coerceIn(null, Rank(4)).value)
                println(5L.coerceIn(1L, 4L))
                try {
                    Rank(3).coerceIn(Rank(4), Rank(2))
                } catch (_: IllegalArgumentException) {
                    println("rejected")
                }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "c\n2\n3\n4\n4\nrejected\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bundledKotlinComparatorSAMImplementsJDKInterface(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4("""
            fun describe(c: Comparator<Int>, a: Int, b: Int) = c.compare(a, b)
            fun main() {
                val c = Comparator<Int> { a, b -> b - a }
                println(describe(c, 1, 2))
                println(describe(c, 2, 1))
                println(describe(c, 5, 5))
                val byLength: Comparator<String> = Comparator { a, b -> a.length - b.length }
                println(byLength.compare("ab", "abc"))
                println(byLength.compare("abc", "a"))
            }
            """, expected: "1\n-1\n0\n-1\n2\n", mode: mode, root: root)

            let classes = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let listing = mode == .jvmJar
                ? try jvmTool("jar", ["tf", classes.path], root: root).stdout
                : (try? FileManager.default.contentsOfDirectory(atPath: classes.path))?.joined(separator: "\n") ?? ""
            let samName = listing.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .first { $0.contains("$SAM") && $0.hasSuffix(".class") }
                .map { String($0.dropLast(".class".count)) }
            let wrapper = try #require(samName, "no $SAM wrapper class in \(listing)")
            let inspection = try javap(["-cp", classes.path, wrapper])
            #expect(inspection.stdout.contains("implements java.util.Comparator"), "\(inspection.stdout)")
        }
    }
}
#endif

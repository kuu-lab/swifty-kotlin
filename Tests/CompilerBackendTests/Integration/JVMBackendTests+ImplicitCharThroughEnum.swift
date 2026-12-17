#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitCharCodePropertiesUseTheirBoundReceivers(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM4(#"""
            operator fun Char.plus(s: String): Int = code + s.length
            class Other
            fun withOther(block: Other.() -> Int): Int = Other().block()
            fun withChar(value: Char, block: Char.() -> Int): Int = value.block()
            fun Char.read(): Int = code
            fun Char.explicit(): Int = this.code
            fun Char.outer(): Int = withOther { code }
            fun Char.inner(): Int = withChar('z') { code }
            fun Char.shadowed(): Int { val code = 7; return code }
            fun Char.captured(): () -> Int = { code }
            class Holder(val code: Int) {
                fun Char.total(): Int = code + this@Holder.code
                fun run(): Int = 'a'.total()
            }
            class Named(val code: Int) { fun read(): Int = code }
            fun source(): Char { print("C"); return 'a' }
            fun main() {
                println('a'.plus("bc"))
                println('a'.read()); println('a'.explicit())
                println('a'.outer()); println('a'.inner()); println('a'.shadowed())
                println(Holder(900).run()); println(Named(42).read())
                println('x'.captured()()); println(source().read())
                val present: Char? = 'a'
                val absent: Char? = null
                println(present?.read()); println(absent?.read())
                println('\uffff'.read()); println('\u0000'.read()); println('\ud83d'.read())
            }
            """#, expected: "99\n97\n97\n97\n122\n7\n997\n42\n120\nC97\n97\nnull\n65535\n0\n55357\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [
        "fun main() { println(code) }",
        "fun String.read(): Int = code",
        "fun main() { val code: String = \"x\"; val value: Int = code }",
        "fun main() { val value: String = 'a'.code }",
        "fun Char?.unsafe(): Int = code",
    ])
    func implicitCharCodeKeepsInvalidReceiverAndValueUsesRejected(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitEnumPropertiesUseEnumReceiverAndStaticEntries(mode: EmitMode) throws {
        try runRuntimeParity("""
        interface Labeled { val label: String }

        enum class Room : Labeled {
            NORTH, SOUTH;

            override val label = "$name:$ordinal"

            fun local(name: String, ordinal: Int) = "$name:$ordinal"

            companion object {
                fun first(): Room = entries[0]
                fun size(): Int = entries.size
            }
        }

        fun main() {
            val north: Labeled = Room.first()
            println(north.label)
            println(Room.SOUTH.label)
            println(Room.SOUTH.local("local", 7))
            println(Room.size())
        }
        """, expected: "NORTH:0\nSOUTH:1\nlocal:7\n2\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test
    func jvmEnumCompanionCanCallValuesWithoutQualifier() throws {
        let library = try ownStdlibLibrary()
        let source = """
        enum class Channel {
            BLOG, VIDEO;
            companion object {
                fun find(id: String): Channel? = values().firstOrNull { it.name == id }
            }
        }
        fun main() {
            println(Channel.find("VIDEO"))
            println(Channel.find("ABSENT"))
            println(Channel.values().lastIndex)
        }
        """
        try assertJVMOutput(source, expected: "VIDEO\nnull\n1\n", moduleName: "M22", inputName: "Main.kt", classpath: [library.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif

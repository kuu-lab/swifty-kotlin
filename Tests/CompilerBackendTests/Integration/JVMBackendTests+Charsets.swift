#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charsetsLinkAsStaticFieldsAndLazyGettersAgainstOwnStdlib() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.text.Charsets;

            class CharsetConsumer {
                public static void main(String[] args) {
                    if (Charsets.INSTANCE == null) throw new AssertionError();
                    System.out.println(Charsets.UTF_8.name());
                    System.out.println(Charsets.UTF_16.name());
                    System.out.println(Charsets.UTF_16BE.name());
                    System.out.println(Charsets.UTF_16LE.name());
                    System.out.println(Charsets.INSTANCE.UTF32().name());
                    System.out.println(Charsets.INSTANCE.UTF32BE().name());
                    System.out.println(Charsets.INSTANCE.UTF32LE().name());
                    System.out.println(Charsets.US_ASCII.name());
                    System.out.println(Charsets.ISO_8859_1.name());
                }
            }
            """.write(to: root.appendingPathComponent("CharsetConsumer.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["--release", "8", "-cp", library.path, "CharsetConsumer.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let output = try jvmTool("java", ["-Xverify:all", "-cp", root.path + ":" + library.path, "CharsetConsumer"], root: root)
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "UTF-8\nUTF-16\nUTF-16BE\nUTF-16LE\nUTF-32\nUTF-32BE\nUTF-32LE\nUS-ASCII\nISO-8859-1\n")
        }
    }

    @Test
    func kotlinCharsetsUtf32LePropertyResolvesAndRunsOnJvm() throws {
        try withWorkspace { root in
            let source = """
            import kotlin.text.Charsets

            fun charsetName(): String = Charsets.UTF_32LE.name()
            """
            let (exit, diagnostics) = try compile(
                source,
                root: root,
                mode: .jvmClass,
                additionalSources: [("CharProgression.kt", "package kotlin.ranges\nclass CharProgression")]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let consumer = """
            public class CharsetConsumer {
                public static void main(String[] args) {
                    System.out.println(HelloKt.charsetName());
                }
            }
            """
            let javaSource = root.appendingPathComponent("CharsetConsumer.java")
            try consumer.write(to: javaSource, atomically: true, encoding: .utf8)
            let javaCompilation = try javac(["-cp", classes, "-d", classes, javaSource.path])
            try #require(javaCompilation.exitCode == 0, "\(javaCompilation.stderr)")
            let run = try java(["-cp", classes, "CharsetConsumer"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "UTF-32LE\n")
        }
    }

    @Test
    func jvmCharsetsAndCharProgressionResolveAgainstOwnStdlib() throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            import kotlin.ranges.CharProgression
            import kotlin.text.Charsets

            fun charsetName(progression: CharProgression): String =
                Charsets.UTF_32LE.name() + progression.first

            fun main() {
                println(charsetName(CharProgression('a', 'd', 1)))
            }
            """
            let (exit, diagnostics) = try compile(
                source,
                root: root,
                mode: .jvmClass,
                classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let bytecode = try javap(["-c", "-cp", classes, "HelloKt"])
            #expect(bytecode.stdout.contains("CharProgression.getFirst:()C"))
            let execution = try java(["-cp", classes + ":" + library.path, "HelloKt"])
            #expect(execution.stdout == "UTF-32LEa\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func stockKotlinUtf32PropertiesLinkAgainstOwnStdlib() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            fun main() {
                println(Charsets.UTF_32.name())
                println(Charsets.UTF_32BE.name())
                println(Charsets.UTF_32LE.name())
            }
            """
            try source.write(to: root.appendingPathComponent("Utf32Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("utf32.jar")
            let compiled = try jvmTool("kotlinc", ["Utf32Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let expected = "UTF-32\nUTF-32BE\nUTF-32LE\n"
            for runtime in [official, own.path] {
                let result = try java(["-Xverify:all", "-cp", app.path + ":" + runtime, "Utf32ProbeKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == expected)
            }
        }
    }

    @Test
    func accessorJvmNameRenamesPhysicalGetterAndSetter() throws {
        try withWorkspace { root in
            let source = #"""
            object Holder {
                private var cache: String? = null
                @get:JvmName("UTF32")
                val UTF_32: String get() = cache ?: "x".also { cache = it }
                @get:JvmName("flagOn") @set:JvmName("flagSet")
                var flag: Boolean = false
                @get:JvmName("""rawName""")
                val raw: Int = 1
                @get:JvmName(CONST_NAME)
                val viaConst: Int = 2
                @get:JvmName("\u0072eadEscaped")
                val escaped: Int = 3
                @get:JvmName("read" + "Joined")
                val joined: Int = 4
                @get:JvmName("readCount") @set:JvmName("writeCount")
                var count: UInt = 0u
            }
            object Shadow {
                const val CONST_NAME = "fromObject"
                @get:JvmName(CONST_NAME)
                val value: Int = 5
            }
            object Outer {
                const val CONST_NAME = "fromOuter"
                class Inner {
                    companion object { const val CONST_NAME = "fromCompanion" }
                    @get:JvmName(CONST_NAME)
                    val value: Int = 6
                }
            }
            const val CONST_NAME = "constName"
            fun main() {
                println(Holder.UTF_32)
                Holder.flag = true
                println(Holder.flag)
                Holder.count = 7u
                println(Holder.count + Holder.raw.toUInt() + Holder.viaConst.toUInt())
            }
            """#
            let runtime = try m11Runtime()
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: runtime.components(separatedBy: ":"))
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + runtime, "MainKt"])
            #expect(run.stdout == "x\ntrue\n10\n")
            let listing = try jvmTool("javap", ["-cp", app.path + ":" + runtime, "Holder"], root: root)
            #expect(listing.stdout.contains("UTF32()"))
            #expect(listing.stdout.contains("flagOn()"))
            #expect(listing.stdout.contains("flagSet(boolean)"))
            #expect(!listing.stdout.contains("getUTF_32"))
            #expect(listing.stdout.contains("rawName()"))
            #expect(listing.stdout.contains("constName()"))
            #expect(listing.stdout.contains("readEscaped()"))
            let shadow = try jvmTool("javap", ["-cp", app.path + ":" + runtime, "Shadow"], root: root)
            #expect(shadow.stdout.contains("fromObject()"))
            #expect(!shadow.stdout.contains("constName()"))
            let inner = try jvmTool("javap", ["-cp", app.path + ":" + runtime, "Outer$Inner"], root: root)
            #expect(inner.stdout.contains("fromCompanion()"))
            #expect(!inner.stdout.contains("fromOuter()"))
            #expect(listing.stdout.contains("readJoined()"))
            #expect(listing.stdout.contains("readCount()"))
            #expect(listing.stdout.contains("writeCount(int)"))
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func wideConstantIndicesAndDeterministicArchive() throws {
        try withWorkspace { root in
            let source = "fun main() {\n" + (0..<300).map { "println(\"line\($0)\")" }.joined(separator: "\n") + "\n}"
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            let output = root.appendingPathComponent("hello.jar")
            let first = try Data(contentsOf: output)
            let bytes = [UInt8](first)
            let directory = try ZipArchive(bytes: bytes)
            let endRecordOffset = bytes.count - 22
            func u32(_ offset: Int) -> UInt32 {
                (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
            }
            try #require(endRecordOffset >= 0)
            try #require(u32(endRecordOffset) == 0x06054b50)
            var centralOffset = Int(u32(endRecordOffset + 16))
            for entry in directory.entries {
                try #require(centralOffset + 46 <= endRecordOffset)
                try #require(u32(centralOffset) == 0x02014b50)
                let localOffset = Int(u32(centralOffset + 42))
                try #require(localOffset + 30 <= centralOffset)
                try #require(u32(localOffset) == 0x04034b50)
                #expect(u32(centralOffset + 12) == 0x00210000)
                #expect(u32(localOffset + 10) == 0x00210000)
                let nameLength = entry.name.utf8.count
                try #require(centralOffset + 46 + nameLength <= endRecordOffset)
                #expect(String(decoding: bytes[(centralOffset + 46)..<(centralOffset + 46 + nameLength)], as: UTF8.self) == entry.name)
                centralOffset += 46 + nameLength
            }
            #expect(centralOffset == endRecordOffset)
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            #expect(try Data(contentsOf: output) == first)
            let execution = try java(["-jar", output.path])
            #expect(execution.stdout == (0..<300).map { "line\($0)\n" }.joined())
        }
    }

    @Test(arguments: [65_536, 8_000])
    func rejectsClassfileLimitsWithoutReplacingExistingOutput(size: Int) throws {
        try withWorkspace { root in
            let output = root.appendingPathComponent("hello.jar")
            let original = Data("previous output".utf8)
            try original.write(to: output)
            let body = size == 65_536
                ? "println(\"" + String(repeating: "a", count: size) + "\")"
                : String(repeating: "println(\"a\")\n", count: size)
            let result = try compile("fun main() {\n\(body)\n}", root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.code == "KSWIFTK-JVM-0002" })
            #expect(try Data(contentsOf: output) == original)
        }
    }

    @Test
    func libraryJarIsCallableFromJavaAndOfficialKotlin() throws {
        try withWorkspace { root in
            let dependency = try javaFixture(root)
            let result = try compile("""
            package api
            import dep.Counter
            fun add(left: Int, right: Int): Int = left + right
            fun echo(text: String): String = text
            fun maybe(text: String?): String? = text
            fun platform() = Counter.echo("platform")
            fun box(number: Int): Any = number
            fun counter(): Counter = Counter(5)
            internal fun hidden(): Int = 20
            private fun secret(): Int = 30
            fun composed(`é`: Int): Int = `é`
            fun decomposed(`e\u{0301}`: Int): Int = `e\u{0301}`
            """, root: root, mode: .jvmJar, classpath: [dependency.path])
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            let jar = root.appendingPathComponent("hello.jar")
            let archive = try ZipArchive(data: Data(contentsOf: jar))
            #expect(archive.entries.contains { $0.name == "META-INF/JVMTest.kotlin_module" })
            let manifest = try #require(archive.entries.first { $0.name == "META-INF/MANIFEST.MF" })
            #expect(!String(decoding: try archive.contents(of: manifest), as: UTF8.self).contains("Main-Class"))
            try """
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(api.HelloKt.add(20, 22));
                    System.out.println(api.HelloKt.echo("Java"));
                    System.out.println(api.HelloKt.maybe(null));
                    System.out.println(api.HelloKt.counter().add(1));
                    try { api.HelloKt.echo(null); throw new AssertionError("missing null check"); }
                    catch (NullPointerException expected) { System.out.println("null checked"); }
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar.path + ":" + dependency.path, "JavaConsumer.java"], root: root)
            let javaRun = try java(["-cp", root.path + ":" + jar.path + ":" + dependency.path, "JavaConsumer"])
            #expect(javaRun.stdout == "42\nJava\nnull\n6\nnull checked\n")
            try """
            import api.add
            import api.echo
            import api.maybe
            import api.platform
            import api.box
            import api.counter
            import api.composed
            import api.decomposed
            fun main() {
                println(add(right = 20, left = 22))
                println(echo(text = "Kotlin"))
                println(maybe(null))
                val nonNull: String = platform()
                println(nonNull)
                println(box(42))
                println(counter().add(1))
                println(composed(`é` = 1))
                println(decomposed(`e\u{0301}` = 2))
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", jar.path + ":" + dependency.path, "-include-runtime", "-d", "consumer.jar"], root: root)
            let kotlinRun = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + jar.path + ":" + dependency.path, "ConsumerKt"])
            #expect(kotlinRun.stdout == "42\nKotlin\nnull\nplatform\n42\n6\n1\n2\n")
            for inaccessible in ["hidden", "secret"] {
                try "import api.\(inaccessible)\nfun use() = \(inaccessible)()".write(to: root.appendingPathComponent("Bad.kt"), atomically: true, encoding: .utf8)
                do {
                    _ = try jvmTool("kotlinc", ["Bad.kt", "-cp", jar.path, "-d", "bad.jar"], root: root)
                    Issue.record("Kotlin accessed \(inaccessible)")
                } catch CommandRunnerError.nonZeroExit(let error) {
                    #expect(error.stderr.lowercased().contains("cannot access"), "\(error.stderr)")
                }
            }
        }
    }

    @Test
    func parallelASTPreservesMultiFileJVMJar() throws {
        try withWorkspace { root in
            let main = """
            import sample.Greeting
            fun main() { println(Greeting.message()) }
            """
            let sources = [
                ("Greeting.kt", """
                package sample
                object Greeting {
                    class Nested { fun suffix(): String = "world" }
                    fun message(): String = prefix() + Nested().suffix()
                }
                """),
                ("Prefix.kt", """
                package sample
                fun prefix(): String = "hello "
                """),
            ]
            let serial = try compile(main, root: root, mode: .jvmJar, additionalSources: sources)
            try #require(serial.0 == 0, "\(serial.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar")
            let expected = try Data(contentsOf: jar)
            let archive = try ZipArchive(data: expected)
            let names = archive.entries.map(\.name)
            #expect(names.first == "META-INF/MANIFEST.MF")
            for name in ["HelloKt.class", "sample/Greeting.class", "sample/Greeting$Nested.class", "sample/PrefixKt.class", "META-INF/JVMTest.kotlin_module"] {
                #expect(names.contains(name))
            }

            let parallel = try compile(
                main, root: root, mode: .jvmJar, flags: ["jobs=4"], additionalSources: sources
            )
            try #require(parallel.0 == 0, "\(parallel.1.map(\.message))")
            #expect(try Data(contentsOf: jar) == expected)
            let result = try java(["-jar", jar.path])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "hello world\n")
            #expect(result.stderr.isEmpty)

            let classOutput = try compile(main, root: root, mode: .jvmClass, additionalSources: sources)
            try #require(classOutput.0 == 0, "\(classOutput.1.map(\.message))")
            let classes = root.appendingPathComponent("classes")
            let classRun = try java(["-cp", classes.path, "HelloKt"])
            #expect(classRun.exitCode == 0, "\(classRun.stderr)")
            #expect(classRun.stdout == result.stdout)
            #expect(classRun.stderr == result.stderr)
            let module = try #require(archive.entry(named: "META-INF/JVMTest.kotlin_module"))
            #expect(try Data(archive.contents(of: module)) == Data(contentsOf: classes.appendingPathComponent(module.name)))
        }
    }

    @Test
    func jvmFileNameAndArgumentMainPreserveLauncherArguments() throws {
        try withWorkspace { root in
            let artifact = root.appendingPathComponent("hello.jar")
            try assertJVMOutputInWorkspace(
                """
            @file:JvmName("NamedLauncher")

            fun main(args: Array<String>) { println(args[0]); println(args.size) }
            """,
                root: root,
                expected: "first\n2\n", mode: .jvmJar,
                programArguments: ["first", "second"]
            )
            let archive = try ZipArchive(data: Data(contentsOf: artifact))
            #expect(archive.entries.contains { $0.name == "NamedLauncher.class" })
            let manifest = try #require(archive.entry(named: "META-INF/MANIFEST.MF"))
            let text = String(decoding: try archive.contents(of: manifest), as: UTF8.self)
            #expect(text.components(separatedBy: "\r\n").contains("Main-Class: NamedLauncher"))
        }
    }

    @Test
    func intDigitToCharExecutesWithKotlinRuntime() throws {
        let runtime = try m11Runtime()
        let runtimeJars = runtime.split(separator: ":").map(String.init)
        let source = """
        fun main() {
            println(7.digitToChar())
            println(10.digitToChar(16))
            println(35.digitToChar(36))
        }
        """

        try withWorkspace { root in
            let bundledResult = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(bundledResult.0 == 0, "\(bundledResult.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path
            let archive = try ZipArchive(data: Data(contentsOf: URL(fileURLWithPath: jar)))
            let names = archive.entries.map(\.name)
            #expect(names.contains("META-INF/KSwiftKStdlib.kotlin_module"))
            #expect(names.count == Set(names).count)
            #expect(names.filter { $0 == "kotlin/Unit.class" }.count == 1)
            let bundledExecution = try java(["-jar", jar])
            #expect(bundledExecution.exitCode == 0)
            #expect(bundledExecution.stdout == "7\nA\nZ\n")
            #expect(bundledExecution.stderr.isEmpty)

            let externalRuntimeResult = try compile(source, root: root, mode: .jvmJar, classpath: runtimeJars)
            try #require(externalRuntimeResult.0 == 0, "\(externalRuntimeResult.1.map(\.message))")
            let externalRuntimeExecution = try java(["-cp", jar + ":" + runtime, "HelloKt"])
            #expect(externalRuntimeExecution.exitCode == 0)
            #expect(externalRuntimeExecution.stdout == bundledExecution.stdout)
            #expect(externalRuntimeExecution.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0)
            #expect(reference.stdout == bundledExecution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test
    func stdlibSourceRuntimeStringsAndCollections() throws {
        try withWorkspace { root in
            let library = try m22Build(root: root, name: "kswiftk-stdlib.jar", stdlib: true)
            try #require(library.1 == 0, "\(library.2.map(\.message))")
            let foreign = root.appendingPathComponent("foreign")
            try FileManager.default.createDirectory(at: foreign, withIntermediateDirectories: true)
            try """
            public final class OpaqueText implements CharSequence {
                public int length() { return 1; }
                public char charAt(int i) { return 'x'; }
                public CharSequence subSequence(int a, int b) { return "x".subSequence(a, b); }
                public String toString() { return "y"; }
            }
            """.write(to: root.appendingPathComponent("OpaqueText.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-d", foreign.path, "OpaqueText.java"], root: root)
            let source = #"""
            fun String.self(): String = "$this"
            data class Ranked(val key: Int, val label: String): Comparable<Ranked> {
                override fun compareTo(other: Ranked): Int = key.compareTo(other.key)
            }
            var hashes = 0
            class Key { override fun hashCode(): Int { hashes++; return 1 } }
            class EquivalentKey(val label: String) {
                override fun equals(other: Any?): Boolean = other is EquivalentKey
                override fun hashCode(): Int = 1
                override fun toString(): String = label
            }
            fun main() {
                println("receiver".self())
                val opaque = OpaqueText() as CharSequence
                println("x".contains(opaque)); println("y".contains(opaque))
                val missing: String? = null
                println(missing.orEmpty()); println(missing.isNullOrBlank()); println(missing.isNullOrEmpty())
                println(" \t\n\u00a0".isBlank()); println(" a ".isNotBlank())
                println(' '.isWhitespace()); println('\u00a0'.isWhitespace()); println('x'.isWhitespace())
                println("hello".first()); println("hello".last()); println("".firstOrNull()); println("".lastOrNull())
                println("hello".take(2)); println("hello".takeLast(2)); println("hello".drop(2)); println("hello".dropLast(2))
                println("hello".take(20)); println("hello".drop(20))
                println("x".padStart(3, '0')); println("x".padEnd(3, '!')); println("ab".repeat(3))
                println("aß".uppercase()); println("IABC".lowercase()); println("a😀b".reversed())
                println("TRUE".toBoolean()); println(missing.toBoolean()); println("true".toBooleanStrict()); println("TRUE".toBooleanStrictOrNull())
                println("7f".toByte(16)); println("32767".toShort()); println("ff".toInt(16)); println("-9223372036854775808".toLong())
                println("128".toByteOrNull()); println("-1".toIntOrNull()); println("x".toLongOrNull()); println("1.5".toFloat()); println("NaN".toDoubleOrNull())
                try { "x".take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "x".toIntOrNull(1) } catch (e: IllegalArgumentException) { println(e.message) }
                try { "bad".toBooleanStrict() } catch (e: IllegalArgumentException) { println(e.message) }
                println("  \u00a0x ".trim()); println("  x ".trimStart()); println(" x  ".trimEnd())
                println("__x__".trim('_')); println("__x__".trimStart('_')); println("__x__".trimEnd('_'))
                println("<text>".removeSurrounding("<", ">")); println("prefix:value".removePrefix("prefix:")); println("value:end".removeSuffix(":end"))
                println("ABC".startsWith("a", ignoreCase = true)); println("ABC".endsWith('c', ignoreCase = true)); println("ABC".contains("b", ignoreCase = true))
                val sequence: CharSequence = "AbCd"
                println("Ab" in sequence); println("bc" in sequence); println('b' in sequence); println('a' in sequence)
                println(sequence.contains(other = "bc", ignoreCase = true)); println(sequence.contains(char = 'a', ignoreCase = true))
                println(sequence.contains("Ab")); println(sequence.contains('b'))
                println("a:b:c".substringBefore(':')); println("a:b:c".substringAfter(":")); println("a:b:c".substringBeforeLast(":")); println("a:b:c".substringAfterLast(':'))
                println("a:b:c".replaceAfterLast(":", "X", "MISS")); println("abc".replaceAfterLast(":", "X", "MISS")); println("abc".replaceAfterLast(":", "X"))
                println("abc".replaceAfterLast("", "X", "MISS")); println("".replaceAfterLast("", "X", "MISS")); println("abc".replaceAfterLast("abc", "X", "MISS"))
                println("abc".replaceAfterLast("c", "X", "MISS")); println("a:b:c".replaceAfterLast(':', "X", "MISS")); println("abc".replaceAfterLast(':', "X", "MISS"))
                println("abc".replaceAfterLast(':', "X")); println("abc".replaceAfterLast('a', "X", "MISS"))
                println("abc".substringBefore("x", "missing")); println("abc".replace("", "-")); println("aAa".replace('a', 'x', true)); println("aAa".replaceFirst("A", "x", true))
                println("a".compareTo("B", true)); println("abc".indexOf("", 100)); println("abc".lastIndexOf("", 100, true))
                val text: CharSequence = StringBuilder("ab")
                for (n in listOf(-5, -1, 0, 1, 2, 3, 100)) {
                    println(text.indexOf("", n)); println(text.lastIndexOf("", n)); println(text.lastIndexOf("", n, true))
                }
                val values = listOf(3, 1, 3, 2)
                println(values.toList()); println(values.toMutableList()); println(values.toSet()); println(values.toMutableSet())
                println(values.distinct()); println(values.reversed()); println(values.sorted()); println(values.sortedDescending())
                val ranked = listOf(Ranked(1, "a"), Ranked(2, "b"), Ranked(1, "c"), Ranked(2, "d"))
                println(ranked.sortedDescending().joinToString { it.label })
                val key = Key(); val single = listOf(key to 1).toMap(); println(hashes); println(single.size)
                println(values.take(2)); println(values.drop(2)); println(values.take(20)); println(values.drop(20))
                println(values.joinToString()); println(values.joinToString("/", "[", "]", 2, "more") { "v$it" })
                println(listOf("a" to 1, "b" to 2, "a" to 3).toMap())
                val first = EquivalentKey("first"); val last = EquivalentKey("last")
                println(listOf(first to 1, last to 2).toMap())
                try { values.take(-1) } catch (e: IllegalArgumentException) { println(e.message) }
                val function: (Int) -> Int = { it + 1 }; println(function(41))
            }
            """#
            let output = try m22Build(root: root, sources: [("Strings.kt", source)], name: "app.jar", mode: .jvmJar, classpath: [library.0.path, foreign.path])
            try #require(output.1 == 0, "\(output.2.map(\.message))")
            let candidate = try java(["-cp", output.0.path + ":" + library.0.path + ":" + foreign.path, "StringsKt"])
            _ = try jvmTool("kotlinc", ["Strings.kt", "-cp", foreign.path, "-d", "reference.jar"], root: root)
            let runtime = try m11Runtime()
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + foreign.path + ":" + runtime, "StringsKt"])
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stderr.isEmpty)
            _ = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.0.path + ":" + foreign.path, "Strings.kt", "-d", "consumer.jar"], root: root)
            let consumer = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + library.0.path + ":" + foreign.path, "StringsKt"])
            #expect(consumer.stdout == reference.stdout)
            #expect(consumer.stderr.isEmpty)
            let app = try ZipArchive(data: Data(contentsOf: output.0))
            #expect(!app.entries.contains { $0.name == "kotlin/Unit.class" || $0.name.hasPrefix("kotlin/jvm/functions/") })
            let archive = try ZipArchive(data: Data(contentsOf: library.0))
            for name in ["kotlin/jvm/internal/InlineMarker.class", "kotlin/jvm/internal/Intrinsics.class", "kotlin/UninitializedPropertyAccessException.class"] {
                #expect(archive.entries.contains { $0.name == name })
            }
            let report = try #require(archive.entries.first { $0.name == "META-INF/kswiftk-stdlib-coverage.json" })
            let data = Data(try archive.contents(of: report))
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(json["schemaVersion"] as? Int == 1)
            let present = try #require(json["abiPresent"] as? Int)
            let missing = try #require(json["abiMissing"] as? Int)
            let apis = try #require(json["apis"] as? [[String: Any]])
            #expect(present + missing == apis.count)
            #expect(apis.contains { $0["owner"] as? String == "kotlin/text/StringsKt" && $0["name"] as? String == "take" && $0["status"] as? String == "jar_abi_present" })
        }
    }

    @Test
    func m9JarDefaultArgumentsInnerAndDataObjectABI() throws {
        try withWorkspace { root in
            let source = """
            package api
            interface Getter<T> { fun get(): T }
            fun <T> getter(value: T) = object: Getter<T> { override fun get(): T = value }
            fun anonymous() = object { val value = 42 }
            fun supplier() = { object: Getter<Int> { override fun get(): Int = 42 } }
            class Holder { val value = object: Getter<Int> { override fun get(): Int = 42 } }
            data object Done
            class Outer(val n: Int = 20) {
                inner class Inner(val value: Int = n) { fun sum(delta: Int = 2): Int = n + value + delta }
            }
            interface Value { fun value(n: Int = 21): Int }
            class Impl: Value { override fun value(n: Int): Int = n * 2 }
            fun sum(a: Int = 20, b: Int = 22): Int = a + b
            fun Int.add(n: Int = 2): Int = this + n
            inline fun calculate(n: Int = 21, block: (Int) -> Int = { it * 2 }): Int = block(n)
            inline fun guarded(n: Int = 1, block: () -> Int): Int {
                try { return block() + n } finally { println("finally") }
            }
            suspend fun suspended(n: Int = 42): Int = n
            """
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            try """
            import api.*
            fun early(): Int { calculate(block = { return 42 }); return 0 }
            fun finalEarly(): Int { guarded(block = { return 42 }); return 0 }
            suspend fun main() {
                println(early())
                println(finalEarly())
                println(sum(b = 22))
                println(getter(supplier()().get()).get())
                println(40.add())
                val outer = Outer()
                println(outer.Inner().sum())
                println(outer.Inner(value = 10).sum(delta = 12))
                val v: Value = Impl()
                println(v.value())
                println(calculate())
                println(calculate(block = { it + 1 }))
                println(suspended())
                println(Done)
            }
            """.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-classpath", "hello.jar", "-include-runtime", "-d", "consumer.jar"], root: root)
            for order in ["hello.jar:consumer.jar", "consumer.jar:hello.jar"] {
                let cp = order.split(separator: ":").map { root.appendingPathComponent(String($0)).path }.joined(separator: ":")
                let run = try java(["-cp", cp, "ConsumerKt"])
                #expect(run.stdout == "42\nfinally\n42\n42\n42\n42\n42\n42\n42\n42\n22\n42\nDone\n")
            }
            try """
            import api.*;
            public class Consumer {
                public static void main(String[] args) throws Exception {
                    Object anonymous = api.HelloKt.anonymous();
                    Outer outer = new Outer();
                    System.out.println(outer.new Inner(20).sum(2));
                    System.out.println(api.HelloKt.sum(20, 22));
                    var ctor = Done.class.getDeclaredConstructor();
                    ctor.setAccessible(true);
                    Object twin = ctor.newInstance();
                    System.out.println(twin.equals(Done.INSTANCE));
                    System.out.println(twin.hashCode() == Done.INSTANCE.hashCode());
                    System.out.println(!java.lang.reflect.Modifier.isStatic(Outer.Inner.class.getModifiers()));
                    System.out.println(Outer.Inner.class.getEnclosingClass() == Outer.class);
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", "hello.jar", "Consumer.java"], root: root)
            let run = try java(["-cp", root.path + ":" + root.appendingPathComponent("hello.jar").path, "Consumer"])
            #expect(run.stdout == "42\n42\ntrue\ntrue\ntrue\ntrue\n")
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func helloWorldExecutesOnJVM(mode: EmitMode) throws {
        try withWorkspace { root in
            let result = try compile("fun main() { println(\"Hello World\") }", root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let arguments = mode == .jvmJar
                ? ["-jar", root.appendingPathComponent("hello.jar").path]
                : ["-cp", root.appendingPathComponent("classes").path, "HelloKt"]
            let execution = try java(arguments)
            #expect(execution.stdout == "Hello World\n")
            #expect(execution.stderr.isEmpty)
            if mode == .jvmClass {
                let data = try Data(contentsOf: root.appendingPathComponent("classes/HelloKt.class"))
                #expect(Array(data.prefix(8)) == [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52])
            }
        }
    }

    @Test(arguments: [false, true])
    func importsJavaConstructorsMethodsAndInterfaces(useJarDependency: Bool) throws {
        try withWorkspace { root in
            let dependency = try javaFixture(root)
            let source = """
            import dep.Counter as C
            import dep.Named
            import dep.Child
            fun main() {
                val c: C = C(10)
                println(c.add(3))
                println(C.twice(5))
                println(C.twice(5L))
                println(C.create(2).add(4))
                val n: Named = C.named()
                println(n.name())
                println(n.number())
                println(n.scale(4L, 2.0))
                println(Named.tag())
                println(C.echo("hello"))
                println(C.absent() == null)
                println(C.`object`(42))
                println(C.`object`(null))
                println(c.toString())
                val child = Child()
                println(child.add(2))
                println(child.equals(child))
                println(Child.twice(3))
            }
            """
            let classpath = useJarDependency ? dependency.path : root.appendingPathComponent("deps").path
            try assertJVMOutputInWorkspace(source, root: root, expected: "13\n10\n15\n6\ncounter\n9\n6\nnamed\nhello\ntrue\n42\nnull\nCounter\n7\ntrue\n6\n", mode: .jvmClass, classpath: [classpath], runtimeClasspath: [dependency.path], useJarLauncher: false)
        }
    }

}
#endif

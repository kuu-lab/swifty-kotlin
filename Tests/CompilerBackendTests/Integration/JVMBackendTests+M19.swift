#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        #"fun f(): String { return "abc".windowed(2) { return "bad" }.toString() }"#,
        #"fun f(): String { return "abc".chunked(2) { return "bad" }.toString() }"#,
        #"fun f(): String { return Regex("a").replace("a") { return "bad" } }"#,
        #"fun main() { val b = StringBuilder(); b.length = 2 }"#,
        #"fun main() { StringBuilder(capacity = 2) }"#,
        #"fun main() { StringBuilder().append(value = "x") }"#,
        #"fun main() { StringBuilder().setLength(newLength = 1) }"#,
        #"fun main() { StringBuilder().appendRange(null, 0, 1) }"#,
        #"fun main() { StringBuilder().insertRange(0, null, 0, 1) }"#,
        #"fun main() { val r: Regex? = null; r.matches("x") }"#,
        #"fun main() { println("abc".map { missing }) }"#,
        #"fun main() { println(Regex("a").find("a", unknown = 0)) }"#,
    ])
    func m19InvalidTextProgramsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func charSequencePackedSplitReferencesKeepDeclaredReceiver(mode: EmitMode, official: Bool) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let result = try compile(#"""
            fun main() {
                val cs: CharSequence = StringBuilder("a,b;c")
                val s: String = "a,b;c"
                val chars: (CharSequence, CharArray, Boolean, Int) -> List<String> = CharSequence::split
                val strings: (CharSequence, Array<out String>, Boolean, Int) -> List<String> = CharSequence::split
                val boundChars: (CharArray, Boolean, Int) -> List<String> = cs::split
                val boundStrings: (Array<out String>, Boolean, Int) -> List<String> = cs::split
                val stringChars: (String, CharArray, Boolean, Int) -> List<String> = String::split
                val stringStrings: (String, Array<out String>, Boolean, Int) -> List<String> = String::split
                val boundStringChars: (CharArray, Boolean, Int) -> List<String> = s::split
                val boundStringStrings: (Array<out String>, Boolean, Int) -> List<String> = s::split
                println(chars(cs, charArrayOf(',', ';'), false, 0))
                println(strings(cs, arrayOf(",", ";"), false, 2))
                println(boundChars(charArrayOf(',', ';'), false, 0))
                println(boundStrings(arrayOf(",", ";"), false, 2))
                println(stringChars(s, charArrayOf(','), false, 0))
                println(stringStrings(s, arrayOf(";"), false, 0))
                println(boundStringChars(charArrayOf(','), false, 0))
                println(boundStringStrings(arrayOf(";"), false, 0))
                println(cs.split(',', ';'))
                println(cs.split(",", ";", limit = 2))
                println(s.split(',', ';'))
                println(s.split(",", ";", limit = 2))
                println(cs.split(Regex("[,;]"), 0))
            }
            """#, root: root, mode: mode, classpath: official ? runtime.components(separatedBy: ":") : [])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let output = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "[a, b, c]\n[a, b;c]\n[a, b, c]\n[a, b;c]\n[a, b;c]\n[a,b, c]\n[a, b;c]\n[a,b, c]\n[a, b, c]\n[a, b;c]\n[a, b, c]\n[a, b;c]\n[a, b, c]\n")
            #expect(output.stderr.isEmpty)
        }
    }

    @Test
    func m19JavaAndOfficialKotlinTextConsumers() throws {
        try withWorkspace { root in
            let result = try compile(#"""
            package api
            fun words(input: CharSequence): List<String> = Regex("[a-z]+").findAll(input).map { it.value.uppercase() }.toList()
            fun builder(): StringBuilder = StringBuilder("hello").append('界')
            fun pattern(): Regex = Regex("[0-9]+")
            inline fun change(text: String, transform: (Char) -> Char): String = buildString { text.forEach { append(transform(it)) } }
            fun filter(input: CharSequence, predicate: (Char) -> Boolean): CharSequence = input.filter(predicate)
            """#, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try #"""
            import api.*
            fun early(): String { change("x") { return "early" }; return "bad" }
            fun main() {
                println(words(StringBuilder("one two"))); println(builder()); println(pattern().matches("123"))
                println(change("ab") { if (it == 'a') 'A' else it }); println(early())
                println(filter(StringBuilder("abc")) { it != 'b' })
            }
            """#.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "ConsumerKt"]).stdout == "[ONE, TWO]\nhello界\ntrue\nAb\nearly\nac\n")
            }
            try #"""
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(api.HelloKt.words(new StringBuilder("one two")));
                    System.out.println(api.HelloKt.builder().append(42));
                    System.out.println(api.HelloKt.pattern().matches("123"));
                }
            }
            """#.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "[ONE, TWO]\nhello界42\ntrue\n")
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func regexExtensionReferencesUseVerifiedPhysicalMembers(mode: EmitMode, official: Bool) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let result = try compile(#"""
            fun main() {
                val text: CharSequence = StringBuilder("a,b,c")
                val regex = Regex(",")
                val split: (CharSequence, Regex, Int) -> List<String> = CharSequence::split
                val bound: (Regex, Int) -> List<String> = text::split
                val defaulted: (CharSequence, Regex) -> List<String> = CharSequence::split
                val boundDefaulted: (Regex) -> List<String> = text::split
                val matches: (CharSequence, Regex) -> Boolean = CharSequence::matches
                val contains: (CharSequence, Regex) -> Boolean = CharSequence::contains
                val replace: (CharSequence, Regex, String) -> String = CharSequence::replace
                val transform: (CharSequence, Regex, (MatchResult) -> CharSequence) -> String = CharSequence::replace
                val replaceFirst: (CharSequence, Regex, String) -> String = CharSequence::replaceFirst
                val sequence: (CharSequence, Regex, Int) -> Sequence<String> = CharSequence::splitToSequence
                println(split(text, regex, 2))
                println(bound(regex, 0))
                println(defaulted(text, regex))
                println(boundDefaulted(regex))
                println(matches(text, Regex("a,b,c")))
                println(contains(text, regex))
                println(replace(text, regex, ";"))
                println(transform(text, regex) { "!" })
                println(replaceFirst(text, regex, ";"))
                println(sequence(text, regex, 2).toList())
                try { println((split as kotlin.reflect.KFunction<*>).call(text, regex, 2)) }
                catch (e: Throwable) { println(e::class.simpleName) }
            }
            """#, root: root, mode: mode, classpath: official ? runtime.components(separatedBy: ":") : [])
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let output = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(output.exitCode == 0, "\(output.stderr)")
            #expect(output.stdout == "[a, b,c]\n[a, b, c]\n[a, b, c]\n[a, b, c]\ntrue\ntrue\na;b;c\na!b!c\na;b,c\n[a, b,c]\nIllegalCallableAccessException\n")
            #expect(output.stderr.isEmpty)
        }
    }


}
#endif

#if canImport(Testing)
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownedNullableFloatingParsersPreserveRawBitsAndExceptions() throws {
        let own = try ownStdlibLibrary().path
        let official = try m11Runtime()
        for (classpath, owner) in [
            (own, "kotlin.text.StringsKt"),
            (official, "kotlin.text.StringsKt__StringNumberConversionsJVMKt"),
        ] {
            let abi = try javap(["-v", "-p", "-classpath", classpath, owner])
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            #expect(abi.stdout.contains("kotlin.Metadata("))
            let methods = abi.stdout.components(separatedBy: "\n\n")
            for type in ["Float", "Double"] {
                let name = "to\(type)OrNull"
                let matching = methods.filter { $0.contains(" \(name)(java.lang.String);") }
                try #require(matching.count == 1)
                #expect(matching[0].contains("descriptor: (Ljava/lang/String;)Ljava/lang/\(type);"))
                #expect(matching[0].contains("ACC_PUBLIC, ACC_STATIC"))
                if classpath == own {
                    #expect(matching[0].contains("Class java/lang/NumberFormatException"))
                    #expect(!matching[0].contains("Class java/lang/Throwable"))
                }
            }
        }

        let source = try diffCaseSource("nullable_floating_parsing.kt")
        let expected = try diffCaseSource("nullable_floating_parsing.expected")
        try assertJVMOutput(source, expected: expected, classpath: [own])
        try withWorkspace { root in
            try source.write(to: root.appendingPathComponent("Parsing.kt"), atomically: true, encoding: .utf8)
            let consumer = root.appendingPathComponent("consumer.jar").path
            let compile = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-classpath", own, "Parsing.kt", "-d", consumer,
            ], root: root)
            try #require(compile.exitCode == 0, "\(compile.stderr)")
            let parsed = try java(["-Xverify:all", "-cp", consumer + ":" + own, "ParsingKt"])
            #expect(parsed.exitCode == 0, "\(parsed.stderr)")
            #expect(parsed.stdout == expected)
            #expect(parsed.stderr.isEmpty)

            try #"""
            import kotlin.text.StringsKt;

            public class ParserProbe {
                public static void main(String[] args) {
                    Float single = StringsKt.toFloatOrNull("-0.0f");
                    Double decimal = StringsKt.toDoubleOrNull("NaN");
                    System.out.println(Float.floatToRawIntBits(single));
                    System.out.println(Double.doubleToRawLongBits(decimal));
                    System.out.println(StringsKt.toFloatOrNull("\ud800") == null);
                    System.out.println(StringsKt.toDoubleOrNull("1\udc00") == null);
                    try {
                        StringsKt.toFloatOrNull(null);
                        throw new AssertionError();
                    } catch (NullPointerException expected) {
                        System.out.println("float null");
                    }
                    try {
                        StringsKt.toDoubleOrNull(null);
                        throw new AssertionError();
                    } catch (NullPointerException expected) {
                        System.out.println("double null");
                    }
                }
            }
            """#.write(to: root.appendingPathComponent("ParserProbe.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-proc:none", "-classpath", own, "ParserProbe.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + own, "ParserProbe"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "-2147483648\n9221120237041090560\ntrue\ntrue\nfloat null\ndouble null\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif

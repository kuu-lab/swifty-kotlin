#if canImport(Testing)
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ownedArrayRequireNoNullsKeepsInvariantMetadataAndErasedABI() throws {
        let own = try ownStdlibLibrary().path
        let official = try m11Runtime()
        for (classpath, owner) in [
            (own, "kotlin.collections.ArraysKt"),
            (official, "kotlin.collections.ArraysKt___ArraysKt"),
        ] {
            let abi = try javap(["-p", "-v", "-classpath", classpath, owner])
            try #require(abi.exitCode == 0, "\(abi.stderr)")
            let declarations = abi.stdout.components(separatedBy: "\n\n").filter {
                $0.contains(" requireNoNulls(T[]);")
            }
            try #require(declarations.count == 1)
            let method = declarations[0]
            #expect(method.contains("descriptor: ([Ljava/lang/Object;)[Ljava/lang/Object;"))
            #expect(method.contains("ACC_PUBLIC, ACC_STATIC"))
            #expect(method.contains("<T:Ljava/lang/Object;>([TT;)[TT;"))
        }

        try withWorkspace { root in
            try diffCaseSource("array_require_no_nulls.kt").write(
                to: root.appendingPathComponent("Checked.kt"), atomically: true, encoding: .utf8
            )
            let jar = root.appendingPathComponent("checked.jar").path
            let compiled = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-classpath", own, "Checked.kt", "-d", jar,
            ], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let kotlin = try java(["-Xverify:all", "-cp", jar + ":" + own, "CheckedKt"])
            #expect(kotlin.exitCode == 0, "\(kotlin.stderr)")
            #expect(kotlin.stdout == "true\nafter\nagain\ntrue\ntrue\nnull\n")
            #expect(kotlin.stderr.isEmpty)

            try diffCaseSource("array_require_no_nulls_rejected.kt").write(
                to: root.appendingPathComponent("Rejected.kt"), atomically: true, encoding: .utf8
            )
            for runtime in [own, official] {
                let rejected = try jvmTool("kotlinc", [
                    "-no-stdlib", "-no-reflect", "-classpath", runtime, "Rejected.kt", "-d", "rejected.jar",
                ], root: root)
                #expect(rejected.exitCode != 0)
                for function in ["wrong", "projected", "widened"] {
                    #expect(rejected.stderr.contains("fun " + function + "("), "\(rejected.stderr)")
                }
            }

            try """
            import kotlin.collections.ArraysKt;
            import kotlin.Metadata;
            import java.util.Arrays;

            public class Exercise {
                public static void main(String[] args) {
                    Metadata metadata = ArraysKt.class.getAnnotation(Metadata.class);
                    if (metadata == null || !Arrays.asList(metadata.d2()).contains("requireNoNulls")) {
                        throw new AssertionError("missing Kotlin metadata");
                    }
                    String[] backing = {"a", "b"};
                    String[] result = ArraysKt.requireNoNulls(backing);
                    if (backing != result) throw new AssertionError("copy");
                    result[0] = "after";
                    if (!"after".equals(backing[0])) throw new AssertionError("write");
                    String[] empty = {};
                    if (ArraysKt.requireNoNulls(empty) != empty) throw new AssertionError("empty");
                    try {
                        ArraysKt.requireNoNulls(new String[] {"ok", null});
                        throw new AssertionError("null");
                    } catch (IllegalArgumentException expected) {
                        System.out.println("rejected");
                    }
                }
            }
            """.write(to: root.appendingPathComponent("Exercise.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-proc:none", "-classpath", own, "Exercise.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + own, "Exercise"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "rejected\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charSequenceToCollectionKeepsOfficialJavaSignatureAndDestination() throws {
        try withWorkspace { root in
            let source = #"""
            import java.util.ArrayList;
            import java.util.List;
            import kotlin.text.StringsKt;

            public final class CollectionJava {
                public static void main(String[] args) {
                    List<Object> destination = new ArrayList<>();
                    destination.add("seed");
                    List<Object> result = StringsKt.toCollection(new StringBuilder("qr"), destination);
                    System.out.println(result == destination);
                    System.out.println(result);
                }
            }
            """#
            try source.write(to: root.appendingPathComponent("CollectionJava.java"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            _ = try jvmTool("javac", ["-cp", official, "CollectionJava.java"], root: root)
            for runtime in [official, own] {
                let execution = try java(["-Xverify:all", "-cp", root.path + ":" + runtime, "CollectionJava"])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "true\n[seed, q, r]\n")
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}
#endif

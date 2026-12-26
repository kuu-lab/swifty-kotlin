#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func ignorableReturnValueMatchesOfficialAnnotationContract() throws {
        try withWorkspace { root in
            let own = try ownStdlibLibrary().path
            let official = try m11Runtime()
            let inspector = #"""
            import java.lang.annotation.*;
            public class IgnorableInspector {
                @kotlin.IgnorableReturnValue
                public static int sample() { return 1; }
                public static void main(String[] args) throws Exception {
                    Class<kotlin.IgnorableReturnValue> marker = kotlin.IgnorableReturnValue.class;
                    if (marker.getAnnotation(Retention.class).value() != RetentionPolicy.RUNTIME)
                        throw new AssertionError("retention");
                    if (!java.util.Arrays.equals(marker.getAnnotation(Target.class).value(),
                                                 new ElementType[] { ElementType.METHOD }))
                        throw new AssertionError("target");
                    if (!marker.isAnnotationPresent(Documented.class))
                        throw new AssertionError("documented");
                    if (!IgnorableInspector.class.getDeclaredMethod("sample").isAnnotationPresent(marker))
                        throw new AssertionError("visible method marker");
                    System.out.println("ok");
                }
            }
            """#
            try inspector.write(to: root.appendingPathComponent("IgnorableInspector.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-cp", official, "IgnorableInspector.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            for runtime in [official, own] {
                let result = try java(["-cp", root.path + ":" + runtime, "IgnorableInspector"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == "ok\n")
                #expect(result.stderr.isEmpty)
                let inspection = try javap(["-v", "-p", "-classpath", runtime, "kotlin.IgnorableReturnValue"])
                #expect(inspection.exitCode == 0, "\(inspection.stderr)")
                #expect(inspection.stdout.contains("RuntimeInvisibleAnnotations:"))
                #expect(inspection.stdout.contains("kotlin.SinceKotlin("))
                #expect(inspection.stdout.contains("version=\"2.2\""))
            }
        }
    }
}
#endif

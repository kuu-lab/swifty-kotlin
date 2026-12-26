#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmMultifileMarkerMatchesOfficialAnnotationContract() throws {
        try withWorkspace { root in
            let own = try ownStdlibLibrary().path
            let official = try m11Runtime()
            let source = """
            fun marker(value: JvmMultifileClass?): Boolean = value == null
            fun main() { println(marker(null)) }
            """
            let app = try m22Build(root: root, sources: [("hello.kt", source)], name: "marker", mode: .jvmClass, classpath: [own])
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let inspector = #"""
            import java.lang.annotation.*;
            public class MultifileInspector {
                public static void main(String[] args) {
                    Class<kotlin.jvm.JvmMultifileClass> marker = kotlin.jvm.JvmMultifileClass.class;
                    if (!marker.isAnnotation()) throw new AssertionError("annotation");
                    if (marker.getAnnotation(Retention.class).value() != RetentionPolicy.SOURCE)
                        throw new AssertionError("retention");
                    if (marker.getAnnotation(Target.class).value().length != 0)
                        throw new AssertionError("target");
                    if (!marker.isAnnotationPresent(Documented.class))
                        throw new AssertionError("documented");
                    System.out.println("ok");
                }
            }
            """#
            try inspector.write(to: root.appendingPathComponent("MultifileInspector.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-cp", official, "MultifileInspector.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            for runtime in [official, own] {
                let probe = try java(["-cp", app.0.path + ":" + runtime, "HelloKt"])
                #expect(probe.stdout == "true\n")
                #expect(probe.stderr.isEmpty)
                let result = try java(["-cp", root.path + ":" + runtime, "MultifileInspector"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == "ok\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif

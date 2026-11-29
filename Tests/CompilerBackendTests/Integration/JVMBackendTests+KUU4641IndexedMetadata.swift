#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4641KotlinSupertypeMetadataIDsAbove127Decode() throws {
        try withWorkspace { root in
            let parentNames = (0..<130).map { "Parent\($0)" }
            let declarations = parentNames.map { "interface \($0)" }.joined(separator: "\n")
            let fixture = """
            package fixture
            \(declarations)
            class ManyParents : \(parentNames.joined(separator: ", "))
            """
            try fixture.write(to: root.appendingPathComponent("Fixture.kt"), atomically: true, encoding: .utf8)
            let kotlinc = try jvmTool("kotlinc", ["-Xuse-type-table", "Fixture.kt", "-d", "fixture.jar"], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")

            let source = """
            import fixture.ManyParents
            import kotlin.reflect.full.*
            import kotlin.reflect.KType

            interface Marker

            fun markerSupertype(): KType = Marker::class.supertypes.single()
            fun implicitAnySupertype(): KType = ManyParents::class.supertypes.last()

            fun main() {
                val types = ManyParents::class.supertypes
                println(types.size)
                println(types[0])
                println(types[127])
                println(types[128])
                println(types[129])
                println(types.last())
            }
            """
            let compilation = try compile(
                source, root: root, mode: .jvmJar,
                classpath: [root.appendingPathComponent("fixture.jar").path]
            )
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let app = root.appendingPathComponent("hello.jar").path
            let classpath = app + ":" + root.appendingPathComponent("fixture.jar").path
            try """
            import java.util.HashSet;
            import java.util.Set;

            public final class ReflectionProbe {
                public static void main(String[] args) throws Exception {
                    Class<?> hello = Class.forName("HelloKt");
                    Object metadataAny = hello.getMethod("markerSupertype").invoke(null);
                    Object runtimeAny = hello.getMethod("implicitAnySupertype").invoke(null);
                    System.out.println(metadataAny.equals(runtimeAny));
                    System.out.println(runtimeAny.equals(metadataAny));
                    System.out.println(metadataAny.hashCode() == runtimeAny.hashCode());
                    Set<Object> set = new HashSet<>();
                    set.add(metadataAny);
                    System.out.println(set.contains(runtimeAny));
                }
            }
            """.write(to: root.appendingPathComponent("ReflectionProbe.java"), atomically: true, encoding: .utf8)
            let probeClasses = root.appendingPathComponent("probe-classes")
            try FileManager.default.createDirectory(at: probeClasses, withIntermediateDirectories: true)
            let probeCompilation = try jvmTool("javac", ["-d", probeClasses.path, "ReflectionProbe.java"], root: root)
            try #require(probeCompilation.exitCode == 0, "\(probeCompilation.stderr)")
            let official = try java(["-cp", classpath + ":" + (try m11Runtime()), "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout.contains("Parent127"))
            #expect(official.stdout.contains("Parent128"))
            #expect(official.stdout.contains("Parent129"))

            let ownStdlib = try ownStdlibLibrary()
            let own = try java(["-cp", classpath + ":" + ownStdlib.path, "HelloKt"])
            #expect(own.exitCode == 0, "\(own.stderr)")
            #expect(own.stdout == official.stdout)
            #expect(own.stderr.isEmpty)
            let officialProbe = try java(["-cp", probeClasses.path + ":" + classpath + ":" + (try m11Runtime()), "ReflectionProbe"])
            #expect(officialProbe.exitCode == 0, "\(officialProbe.stderr)")
            #expect(officialProbe.stdout == "true\ntrue\ntrue\ntrue\n")
            let ownProbe = try java(["-cp", probeClasses.path + ":" + classpath + ":" + ownStdlib.path, "ReflectionProbe"])
            #expect(ownProbe.exitCode == 0, "\(ownProbe.stderr)")
            #expect(ownProbe.stdout == officialProbe.stdout)
        }
    }
}
#endif

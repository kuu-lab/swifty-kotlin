#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledKTypeProjectionStarFieldPreservesSingletonABI() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import java.lang.reflect.Field;
            import java.lang.reflect.Modifier;
            import kotlin.reflect.KTypeProjection;

            public final class ProjectionStarProbe {
                public static void main(String[] args) throws Exception {
                    KTypeProjection star = KTypeProjection.star;
                    Field physical = KTypeProjection.class.getField("star");
                    System.out.println(physical.getType() == KTypeProjection.class
                        && Modifier.isPublic(physical.getModifiers())
                        && Modifier.isStatic(physical.getModifiers())
                        && Modifier.isFinal(physical.getModifiers()));
                    System.out.println(star != null && star == physical.get(null));
                    System.out.println(star == KTypeProjection.Companion.getSTAR());
                    System.out.println(star.getVariance() == null && star.getType() == null);
                    if (args.length != 0) {
                        Field legacy = KTypeProjection.class.getField("STAR");
                        System.out.println(legacy.getType() == KTypeProjection.class
                            && Modifier.isPublic(legacy.getModifiers())
                            && Modifier.isStatic(legacy.getModifiers())
                            && Modifier.isFinal(legacy.getModifiers()));
                        System.out.println(star == legacy.get(null));
                    }
                }
            }
            """.write(to: root.appendingPathComponent("ProjectionStarProbe.java"), atomically: true, encoding: .utf8)
            let officialRuntime = try m11Runtime()
            let compile = try jvmTool("javac", ["-cp", officialRuntime, "-d", root.path, "ProjectionStarProbe.java"], root: root)
            try #require(compile.exitCode == 0, "\(compile.stderr)")
            let official = try java(["-Xverify:all", "-cp", root.path + ":" + officialRuntime, "ProjectionStarProbe"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout == String(repeating: "true\n", count: 4))
            #expect(official.stderr.isEmpty)
            let owned = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "ProjectionStarProbe", "legacy"])
            #expect(owned.exitCode == 0, "\(owned.stderr)")
            #expect(owned.stdout == String(repeating: "true\n", count: 6))
            #expect(owned.stderr.isEmpty)
        }
    }

    @Test
    func precompiledKTypeJavaTypeReturnsTheJavaClass() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            import kotlin.reflect.javaType
            import kotlin.reflect.typeOf

            class Session

            fun names(): List<String> = emptyList()

            @OptIn(ExperimentalStdlibApi::class)
            fun main() {
                println(typeOf<Session>().javaType == Session::class.java)
                println(typeOf<Int>().javaType == Int::class.java)
                println(typeOf<String>().javaType == String::class.java)
                // Nullable primitives box on the JVM: Int? -> java.lang.Integer.
                println(typeOf<Int?>().javaType.name == "java.lang.Integer")
                println(typeOf<Boolean?>().javaType.name == "java.lang.Boolean")
                // A generic return type must not collapse to the raw class.
                try {
                    println(::names.returnType.javaType.name)
                } catch (_: UnsupportedOperationException) {
                    println("rejected")
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("kotlinc", ["Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let result = try java(["-Xverify:all", "-cp", consumer.path + ":" + library.path, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "true\ntrue\ntrue\ntrue\ntrue\nrejected\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func kuu2629SegmentPrivateConstructorPublicSyntheticBridge() throws {
        try withWorkspace { root in
            let library = try m22Build(root: root, name: "stdlib.jar", stdlib: true)
            try #require(library.1 == 0, "stdlib build failed: \(library.2.map(\.message))")

            let support = try repositoryFileSource("Tests/CompilerBackendTests/Fixtures/KUU-2629/JVMRuntimeSupport.kt", file: #filePath)
            let segment = try repositoryFileSource("Sources/CompilerCore/Stdlib/kotlinx/io/Segment.kt", file: #filePath)
            let pool = try repositoryFileSource("Sources/CompilerCore/Stdlib/kotlinx/io/SegmentPool.kt", file: #filePath)
            let output = try m22Build(
                root: root,
                sources: [("JVMRuntimeSupport.kt", support), ("Segment.kt", segment), ("SegmentPool.kt", pool)],
                name: "classes",
                mode: .jvmClass,
                classpath: [library.0.path]
            )
            try #require(output.1 == 0, "Segment classfile generation failed: \(output.2.map(\.message))")

            let probeSource = try repositoryFileSource("Tests/CompilerBackendTests/Fixtures/KUU-2629/SegmentBridgeProbe.java", file: #filePath)
            let probeFile = root.appendingPathComponent("SegmentBridgeProbe.java")
            try probeSource.write(to: probeFile, atomically: true, encoding: .utf8)
            let classpath = output.0.path + ":" + library.0.path
            _ = try jvmTool("javac", ["-cp", classpath, "-d", root.path, probeFile.path], root: root)

            let execution = try java(["-cp", root.path + ":" + classpath, "SegmentBridgeProbe"])
            #expect(execution.stdout == "public synthetic bridge invoked; private constructor retained; writeTo copied bytes\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

#endif

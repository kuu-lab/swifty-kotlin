@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func javaClassDeclaredEnumFieldAnnotationsAcrossStdlibSurfaces() throws {
        let source = """
        @Retention(AnnotationRetention.RUNTIME)
        annotation class First

        @Retention(AnnotationRetention.RUNTIME)
        annotation class Second(val value: String)

        enum class E {
            @First
            E1 {
                fun foo() = "something"
            },

            @Second("OK")
            E2
        }

        fun minimalProbe(type: Class<E>) = type.getDeclaredField("E1")

        fun box(): String {
            val e = E::class.java
            if (!e.desiredAssertionStatus()) return "Fail positive control"
            val e1 = e.getDeclaredField(E.E1.toString()).getAnnotations()
            if (e1.size != 1) return "Fail E1 size: ${e1.toList()}"
            if (e1[0].annotationClass.java != First::class.java) return "Fail E1: ${e1.toList()}"

            val e2 = e.getDeclaredField(E.E2.toString()).getAnnotations()
            if (e2.size != 1) return "Fail E2 size: ${e2.toList()}"
            if (e2[0].annotationClass.java != Second::class.java) return "Fail E2: ${e2.toList()}"

            return (e2[0] as Second).value
        }

        fun main() { print(box()) }
        """
        let artifact = try Self.buildStdlibArtifact()
        let lanes: [(name: String, includeStdlib: Bool, artifact: String?, optimization: OptimizationLevel)] = [
            ("source O0", true, nil, .O0),
            ("source O2", true, nil, .O2),
            ("fresh .kklib O0", false, artifact, .O0),
            ("fresh .kklib O2", false, artifact, .O2),
        ]

        for lane in lanes {
            try withTemporaryFile(contents: source) { input in
                let output = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: output) }
                let options = CompilerOptions(
                    moduleName: "KUU2186JavaClassDeclaredField",
                    inputs: [input],
                    outputPath: output,
                    emit: .executable,
                    target: defaultTargetTriple(),
                    optLevel: lane.optimization,
                    runtimeFlags: ["assertions=always-enable"],
                    includeStdlib: lane.includeStdlib,
                    stdlibLibraryPath: lane.artifact,
                    allowDefaultStdlibLibrary: false
                )
                try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0, "\(lane.name): \(result.stderr)")
                #expect(result.stderr.isEmpty, "\(lane.name): \(result.stderr)")
                #expect(result.stdout == "OK", "\(lane.name): \(result.stdout)")
            }
        }
    }

    @Test
    func javaClassDeclaredFieldMissingNameUsesNoSuchFieldPanicContract() throws {
        let source = """
        enum class E { VALUE }
        fun main() { E::class.java.getDeclaredField("MISSING") }
        """
        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let options = CompilerOptions(
                moduleName: "KUU2186MissingJavaField",
                inputs: [input],
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: .O0,
                includeStdlib: true,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

            var failure: CommandResult?
            do {
                _ = try CommandRunner.run(executable: output, arguments: [])
            } catch let CommandRunnerError.nonZeroExit(result) {
                failure = result
            }
            #expect(failure != nil, "Missing enum field lookup should stop with the documented native panic")
            #expect(failure?.stderr.contains("java.lang.NoSuchFieldException: MISSING") == true)
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func javaClassAnnotationsAcrossStdlibSurfaces() throws {
        let source = """
        import java.lang.annotation.Inherited

        interface A

        data class B<out T : A>(val a: T)

        annotation class Anno

        @Anno
        data class C(val a: Anno)

        data class D<T : Int>(val t: T)

        @Inherited
        @Retention(AnnotationRetention.RUNTIME)
        @Target(AnnotationTarget.CLASS)
        annotation class InheritedTag(val value: String)

        @InheritedTag("base")
        open class Base

        class Child : Base()

        @InheritedTag("child")
        class OverrideChild : Base()

        @InheritedTag("interface")
        interface TaggedInterface

        class ImplementsTaggedInterface : TaggedInterface

        fun box(): String {
            val classToken: Class<C> = C::class.java
            if (!classToken.desiredAssertionStatus()) return "Fail Class token control"

            val b1 = B(object : A {})
            val b2 = B(object : A {})
            if (b1.hashCode() == b2.hashCode()) return "Fail 1"
            if (b1.equals(b2)) return "Fail 2"

            val anno = C::class.java.annotations.filterIsInstance<Anno>().firstOrNull()
                ?: return "Fail annotation lookup"
            val c1 = C(anno)
            val c2 = C(anno)
            if (c1.hashCode() != c2.hashCode()) return "Fail 3"
            if (!c1.equals(c2)) return "Fail 4"

            val inherited = Child::class.java.annotations.filterIsInstance<InheritedTag>().singleOrNull()
                ?: return "Fail inherited annotation"
            if (inherited.value != "base") return "Fail inherited value"
            val overridden = OverrideChild::class.java.annotations.filterIsInstance<InheritedTag>().singleOrNull()
                ?: return "Fail override annotation"
            if (overridden.value != "child") return "Fail override value"
            if (ImplementsTaggedInterface::class.java.annotations.any { it is InheritedTag }) {
                return "Fail interface inheritance"
            }

            val d1 = D<Int>(1)
            val d2 = D<Int>(2)
            if (d1.hashCode() == d2.hashCode()) return "Fail 5"
            if (d1.equals(d2)) return "Fail 6"

            return "OK"
        }

        fun main() { print(box()) }
        """
        let artifact = try Self.buildStdlibArtifact()
        let lane = try #require(OptimizationLevel(rawValue: 0))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("typeParameterWithNonTrivialBound.kt").path
        let output = directory.appendingPathComponent("javaClassAnnotations").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "KUU2345JavaClassAnnotations",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: lane,
            runtimeFlags: ["assertions=always-enable"],
            includeStdlib: false,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        #expect(result.stdout == "OK")
    }
}

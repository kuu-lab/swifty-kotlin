#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func explicitCharStringPlusConcatenatesAndPreservesScalarControls(mode: EmitMode) throws {
        let source = """
        fun left(): Char { print("L"); return 'a' }
        fun right(): String { print("R"); return "bc" }
        fun main() {
            println('a'.plus("bc")); println('a' + "bc")
            println("a".plus("bc")); println(left().plus(right()))
            val present: Char? = 'a'
            val absent: Char? = null
            println(present?.plus("bc")); println(absent?.plus(right()))
            println('a'.plus(2)); println('a'.minus(2)); println('a'.minus('b'))
            println(2.plus(3)); println(7.5.div(2.5))
        }
        """
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: "abc\nabc\nabc\nLRabc\nabc\nnull\nc\n_\n-1\n5\n3.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4665CharSurrogatePredicates(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                println('\\uD7FF'.isHighSurrogate())
                println('\\uD800'.isHighSurrogate())
                println('\\uDBFF'.isHighSurrogate())
                println('\\uDC00'.isHighSurrogate())
                println('\\uDBFF'.isLowSurrogate())
                println('\\uDC00'.isLowSurrogate())
                println('\\uDFFF'.isLowSurrogate())
                println('\\uE000'.isLowSurrogate())
            }
            """
            let expected = "false\ntrue\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\n"
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: mode, classpath: [library.path], mainClass: "HelloKt", expected: expected, expectEmptyStderr: true)

            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + m11Runtime(), "HelloKt"])
            #expect(reference.stdout == expected)
            #expect(reference.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func sizeBalancedClasspathBatchesKeepEveryClass() throws {
        try withWorkspace { root in
            let source = root.appendingPathComponent("Batch.java")
            var lines = ["package probe;", "public class Batch {"]
            for index in 0..<180 {
                let body = index.isMultiple(of: 35)
                    ? "public static final String TEXT = \"\(String(repeating: "a", count: 16_000))\";"
                    : ""
                lines.append("public static class Entry\(index) { \(body) }")
            }
            lines.append("}")
            try lines.joined(separator: "\n").write(to: source, atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try javac(["--release", "8", "-d", classes.path, source.path])
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let archive = root.appendingPathComponent("batch.jar")
            let packaged = try jvmTool("jar", ["--create", "--file", archive.path, "-C", classes.path, "."], root: root)
            try #require(packaged.exitCode == 0, "\(packaged.stderr)")

            let sequential = try JVMClasspathIndex.load([archive.path], archiveJobs: 1)
            let parallel = try JVMClasspathIndex.load([archive.path], archiveJobs: 4)
            #expect(parallel.classes.count == 181)
            #expect(Set(sequential.classes.keys) == Set(parallel.classes.keys))
            #expect(parallel.classes["probe/Batch$Entry175"]?.fields.first?.constantValue != nil)
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaAnnotationRootImportsAsOrdinaryInterface() throws {
        try withWorkspace { root in
            let javaPackage = root.appendingPathComponent("java/lang/annotation")
            try FileManager.default.createDirectory(at: javaPackage, withIntermediateDirectories: true)
            let annotation = javaPackage.appendingPathComponent("Annotation.java")
            try """
            package java.lang.annotation;
            public interface Annotation {
                boolean equals(Object other);
                int hashCode();
                String toString();
                Class<? extends Annotation> annotationType();
            }
            """.write(to: annotation, atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("deps")
            let compiled = try jvmTool("javac", ["--release", "8", "-d", dependency.path, annotation.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import java.lang.annotation.Annotation
            fun typeOf(annotation: Annotation): Class<*> = annotation.annotationType()
            """
            let (_, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [dependency.path])
            #expect(exit == 0, "\(diagnostics.map(\.message))")
        }
    }
}
#endif

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jdkClasspathCacheTracksSelectionAndInPlaceImageChanges() throws {
        try withWorkspace { root in
            let image = root.appendingPathComponent("modules")
            let tool = root.appendingPathComponent("jimage")
            try Data([1]).write(to: image)
            try Data([0]).write(to: tool)
            let date = try #require(image.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
            let store = ContentAddressedStore(rootPath: root.appendingPathComponent("cache").path)
            var extractions = 0

            func read(_ pattern: String) throws -> Data {
                let files = try JVMJDKClasspathCache.load(image: image, jimage: tool, patterns: [pattern], store: store) {
                    extractions += 1
                    return [.init(path: "java/lang/Object.class", contents: try Data(contentsOf: image))]
                }
                return try #require(files.first?.contents)
            }

            #expect(try read("glob:**/java/lang/*.class") == Data([1]))
            #expect(try read("glob:**/java/lang/*.class") == Data([1]))
            #expect(extractions == 1)
            #expect(try read("glob:**/java/util/*.class") == Data([1]))
            #expect(extractions == 2)

            let handle = try FileHandle(forWritingTo: image)
            try handle.write(contentsOf: Data([2]))
            try handle.close()
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: image.path)
            #expect(try read("glob:**/java/lang/*.class") == Data([2]))
            #expect(extractions == 3)
        }
    }

    @Test
    func jdkClasspathImportScanSeesThroughBacktickedSegments() throws {
        let source = """
        package com.example.`annotation`

        import javax.`annotation`.processing.Generated
        import java.`util`.Objects
        import java.`util`.*
        """
        let paths = JVMJDKClasspath.importedPaths(in: source)
        #expect(paths.contains("com.example.`annotation`"))
        #expect(paths.contains("javax.`annotation`.processing.Generated"))
        #expect(paths.contains("java.`util`.Objects"))
        #expect(paths.contains("java.`util`.*"))
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jdkClasspathSyntheticJavaNamesDoNotRedeclare(mode: EmitMode) throws {
        try withWorkspace { root in
            let sources: [(path: String, packageName: String, className: String)] = [
                ("jdk-src/java/io/BufferedReader.java", "java.io", "BufferedReader"),
                ("jdk-src/java/io/BufferedWriter.java", "java.io", "BufferedWriter"),
                ("jdk-src/java/util/concurrent/atomic/AtomicIntegerArray.java", "java.util.concurrent.atomic", "AtomicIntegerArray"),
                ("jdk-src/java/util/concurrent/atomic/AtomicLongArray.java", "java.util.concurrent.atomic", "AtomicLongArray"),
                ("jdk-src/java/math/BigDecimal.java", "java.math", "BigDecimal"),
                ("jdk-src/java/util/Locale.java", "java.util", "Locale"),
            ]
            for source in sources {
                let url = root.appendingPathComponent(source.path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try "package \(source.packageName);\npublic class \(source.className) {}\n".write(to: url, atomically: true, encoding: .utf8)
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "jdk-classes"] + sources.map { $0.path }, root: root)
            _ = try jvmTool("jar", ["cf", "jdk.jar", "-C", "jdk-classes", "."], root: root)

            try assertJVMOutputInWorkspace("fun main() = println(42)", root: root, expected: "42\n", mode: mode, classpath: [root.appendingPathComponent("jdk.jar").path], useJarLauncher: mode == .jvmJar)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jdkSortProfilesPreserveGenericSAMAndExceptions(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        import java.util.Arrays.sort
        import java.util.Collections
        import java.util.Comparator
        import java.security.InvalidParameterException
        data class Job(val finish: Int, val name: String)
        fun main() {
            val numbers = intArrayOf(4, -2, 4, 1)
            sort(numbers); println(numbers.joinToString())
            sort(intArrayOf())
            val jobs: List<Job> = mutableListOf(Job(2, "a"), Job(1, "b"), Job(2, "c"))
            Collections.sort(jobs, Comparator.comparingInt { x: Job -> x.finish })
            for (job in jobs) println(job.name)
            try { throw InvalidParameterException("negative") }
            catch (e: IllegalArgumentException) { println(e.message) }
            println(InvalidParameterException().message)
        }
        """,
            expected: "-2, 1, 4, 4\nb\na\nc\nnegative\nnull\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif

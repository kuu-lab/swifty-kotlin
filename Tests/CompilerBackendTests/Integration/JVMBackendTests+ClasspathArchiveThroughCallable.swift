#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmArchiveCacheUsesContentsAndKeepsCompilationStateLocal() throws {
        try withWorkspace { root in
            let input = root.appendingPathComponent("Library.java")
            let classes = root.appendingPathComponent("classes")
            let dependency = root.appendingPathComponent("dependency.jar")
            let modificationDate = Date(timeIntervalSince1970: 1_700_000_000)
            let cache = JVMClasspathArchiveCache()

            func writeDependency(value: Int) throws -> Int {
                let source = "package dep; public class Library { public static final int VALUE = \(value); }"
                try source.write(to: input, atomically: true, encoding: .utf8)
                _ = try javac(["--release", "8", "-d", classes.path, input.path])
                let classFile = try Data(contentsOf: classes.appendingPathComponent("dep/Library.class"))
                let archive = try JVMJarArchive.emit(className: "dep/Library", classFile: classFile, hasMain: false)
                try archive.write(to: dependency, options: .atomic)
                try FileManager.default.setAttributes([.modificationDate: modificationDate], ofItemAtPath: dependency.path)
                return archive.count
            }

            func expectValue(_ expected: Int32, in index: JVMClasspathIndex) throws {
                let type = try #require(index.classes["dep/Library"])
                let field = try #require(type.fields.first { $0.name == "VALUE" })
                guard case let .int(value)? = field.constantValue else {
                    Issue.record("Expected an integer constant")
                    return
                }
                #expect(value == expected)
            }

            let originalSize = try writeDependency(value: 1)
            let first = try JVMClasspathIndex.load([dependency.path], archiveCache: cache)
            try expectValue(1, in: first)
            first.classes.removeValue(forKey: "dep/Library")
            try expectValue(1, in: JVMClasspathIndex.load([dependency.path], archiveCache: cache))

            #expect(try writeDependency(value: 2) == originalSize)
            try expectValue(2, in: JVMClasspathIndex.load([dependency.path], archiveCache: cache))
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedExtensionsPreserveOperatorAndInfixModifiers() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            import kotlin.reflect.KProperty

            class State<T>(val value: T)
            class Plain
            fun state(): State<String> = State("ready")
            operator fun <T> State<T>.getValue(receiver: Any?, property: KProperty<*>): T = value
            fun Plain.getValue(receiver: Any?, property: KProperty<*>): String = "plain"
            infix fun <T> State<T>.append(suffix: String): String = value.toString() + suffix
            fun <T> State<T>.appendPlain(suffix: String): String = value.toString() + suffix
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let appSource = """
            import fixture.*
            fun main() {
                val state = state()
                val value by state
                println(value.length)
                println(state append "!")
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", appSource)], classpath: classpath, expected: "5\nready!\n")

            let rejected = """
            import fixture.*
            fun reject() {
                val value by Plain()
                println(state() appendPlain "!")
            }
            """
            let (_, rejectExit, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
            #expect(errors.filter { $0.severity == .error }.map(\.code).sorted() == ["KSWIFTK-SEMA-0103", "KSWIFTK-SEMA-0307"])
        }
    }
}
#endif

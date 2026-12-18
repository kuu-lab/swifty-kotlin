#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedInterfaceRetainsDeclarationSiteVariance() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            interface Source<out T> { fun read(): T }
            class Data(val label: String)
            fun source(): Source<Data> = object : Source<Data> {
                override fun read(): Data = Data("value")
            }
            fun consume(source: Source<Any>): String = (source.read() as Data).label
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun widened(): Source<Any> = source()
            fun main() { println(consume(widened())) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "value\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classReaderIndexesKotlinDefaultArgumentMethodsSeparately() throws {
        try withWorkspace { root in
            try """
            package fixture
            fun label(value: String = "task"): String = value
            """.write(to: root.appendingPathComponent("Foreign.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Foreign.kt", "-d", "foreign"], root: root)
            let file = root.appendingPathComponent("foreign/fixture/ForeignKt.class")
            var reader = JVMClassReader(bytes: Array(try Data(contentsOf: file)))
            let info = try reader.read()
            #expect(info.methods.contains { $0.name == "label" })
            #expect(!info.methods.contains { $0.name == "label$default" })
            let method = try #require(info.defaultArgumentMethods.first)
            #expect(method.name == "label$default")
            #expect(method.descriptor == "(Ljava/lang/String;ILjava/lang/Object;)Ljava/lang/String;")
            #expect(method.isStatic)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedEnumsAndMutableStaticFieldsUseTheirClassfileMembers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api;
            public final class Resources {
                public enum Day { FIRST, SECOND }
                public static final class raw {
                    public static int agenda = 17;
                }
            }
            """
            try dependency.write(to: root.appendingPathComponent("Resources.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes")
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            let compiled = try jvmTool("javac", ["-d", classes.path, "Resources.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Resources
            import api.Resources.Day
            fun label(day: Day): String = when (day) {
                Day.FIRST -> "first"
                Day.SECOND -> "second"
            }
            fun main() {
                println(label(Day.SECOND))
                println(Resources.raw.agenda)
                Resources.raw.agenda = 25
                Resources.raw.agenda += 2
                println(Resources.raw.agenda)
            }
            """
            let classpath = [classes.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "second\n17\n27\n")
        }
    }
}
#endif

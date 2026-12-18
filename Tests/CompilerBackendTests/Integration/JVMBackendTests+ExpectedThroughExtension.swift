#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func infersJavaGenericReturnFromCastTarget() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Views {
                public static class View {}
                public static class Label extends View {
                    public String text() { return "label"; }
                }
                public <T extends View> T find() { return (T) new Label(); }
                public <T extends View> T missing() { return null; }
            }
            """.write(to: root.appendingPathComponent("Views.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Views.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Views
            fun main() {
                val views = Views()
                val label = views.find() as Views.Label
                println(label.text())
                println(views.missing() as? Views.Label)
            }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [classes]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + classes + ":" + (try ownStdlibLibrary()).path, "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "label\nnull\n")

            let (_, failure, errors) = try m22Build(
                root: root, sources: [("Reject.kt", "import fixture.Views\nfun invalid() = Views().find() as String")],
                name: "reject.jar", classpath: [classes]
            )
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error })
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func experimentalUuidApiConstructorMatchesRuntimeParity(mode: EmitMode) throws {
        try runRuntimeParity("""
        import kotlin.uuid.ExperimentalUuidApi

        fun main() {
            val marker = ExperimentalUuidApi()
            println(marker is Annotation)
        }
        """, expected: "true\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func anonymousObjectsInTopLevelExtensionsUseFacadePackage(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        let source = """
            @file:kotlin.jvm.JvmName("Functions")
            package demo.facade
            interface Action { fun run(): Int }
            fun <T> Array<T>.make(): Action = object : Action { override fun run(): Int = 42 }
            fun String.make(): Action = object : Action { override fun run(): Int = 17 }
            class Owner { fun create(): Action = object : Action { override fun run(): Int = 23 } }
            fun main() {
                println(arrayOf(1).make().run())
                println("x".make().run())
                println(Owner().create().run())
            }
            """
        try assertJVMOutput(source, expected: "42\n17\n23\n", mode: mode, classpath: runtime.components(separatedBy: ":"), mainClass: "demo.facade.Functions", useJarLauncher: false)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func topLevelExtensionPropertiesReadAndWrite(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            val Int.dbl: Int get() = this * 2
            val String.lastC: Char get() = this[length - 1]
            var StringBuilder.dbl: Int
                get() = length
                set(v) { setLength(v) }
            fun Int.dblAgain(): Int = dbl
            fun main() {
                println(3.dbl)
                println("abc".lastC)
                println(3.dblAgain())
                val builder = StringBuilder("abcdef")
                builder.dbl = 3
                println(builder.dbl)
            }
            """, expected: "6\nc\n6\n3\n", mode: mode, root: root)
        }
    }
}
#endif

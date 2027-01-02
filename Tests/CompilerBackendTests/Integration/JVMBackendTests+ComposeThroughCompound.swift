#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["composeCollectionABI", "coroutineInterceptionABI", "mutablePropertyReferenceABI"])
    func precompiledComposeRuntimeContractsUseRepositoryStdlib(_ name: String) throws {
        let library = try ownStdlibLibrary()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib/\(name).kt")
        try withWorkspace { root in
            let artifact = root.appendingPathComponent("app.jar")
            _ = try jvmTool("kotlinc", ["-no-reflect", "-Xjdk-release=8", "-jvm-default=disable", fixture.path, "-d", artifact.path], root: root)
            let facade = name.prefix(1).uppercased() + name.dropFirst() + "Kt"
            let result = try java(["-Xverify:all", "-cp", artifact.path + ":" + library.path, facade])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "ok\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func composeViewContentIsDeclaredOnceWhenKotlinMetadataIsPresent() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root, stdlib: own)
            for composable in [true, false] {
                let annotation = composable ? "@Composable " : ""
                let source = """
                package androidx.compose.ui.platform
                import androidx.compose.runtime.Composable
                import androidx.compose.runtime.Composer
                import fixture.Bridge

                class ComposeView {
                    fun setContent(content: \(annotation)(Composer, Int) -> Unit) {
                        content(Bridge.COMPOSER, 0)
                    }
                }
                """
                try source.write(to: root.appendingPathComponent("ComposeView.kt"), atomically: true, encoding: .utf8)
                let mode = composable ? "composable" : "ordinary"
                let classes = root.appendingPathComponent("view-\(mode).jar").path
                let producer = try jvmTool(
                    "kotlinc", ["ComposeView.kt", "-classpath", runtime.path, "-d", classes], root: root
                )
                try #require(producer.exitCode == 0, "\(producer.stderr)")
                let classpath = [classes, runtime.path, own.path]
                let index = try JVMClasspathIndex.load(classpath)
                let info = try #require(index.classes["androidx/compose/ui/platform/ComposeView"])
                let method = try #require(info.methods.first {
                    $0.name == "setContent" && $0.descriptor == "(Lkotlin/jvm/functions/Function2;)V"
                })
                let function = try #require(method.kotlinFunction)
                #expect(function.composableParameters == (composable ? [0] : []))
                #expect((index.composeContentMethod != nil) == composable)
                #expect((JVMFrameworkClasspathExposureRules.supplementalMethodProjection(info, named: "setContent", in: index) != nil) == composable)

                let callback = composable ? "{ println(\"content\") }" : "{ _, _ -> println(\"content\") }"
                let consumer = """
                import androidx.compose.ui.platform.ComposeView

                fun main() { ComposeView().setContent \(callback) }
                """
                let (_, exit, diagnostics) = try m22Build(
                    root: root, sources: [("Main.kt", consumer)], name: "app-\(mode).jar", classpath: classpath
                )
                #expect(exit == 0, "\(diagnostics.map(\.message))")
            }
        }
    }
}

extension JVMBackendTests {
}
#endif

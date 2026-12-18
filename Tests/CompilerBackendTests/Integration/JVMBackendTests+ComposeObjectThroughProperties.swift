#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmComposeObjectPropertyIsAValueBesideItsSameNamedFunction() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root)
            let source = """
            import androidx.compose.runtime.Composable
            import androidx.compose.runtime.ReadOnlyComposable

            object Theme {
                val colors: String get() = "colors"
            }

            @Composable fun Theme() {}

            @Composable @ReadOnlyComposable
            fun currentColors(): String = Theme.colors
            """
            let classpath = [runtime.path, own.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let driver = """
            import fixture.Bridge;

            public class Driver {
                public static void main(String[] args) {
                    System.out.println(ScreenKt.currentColors(Bridge.COMPOSER, 0));
                    Bridge.checkClosed(0);
                }
            }
            """
            try driver.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            let appClasspath = ([app.path] + classpath).joined(separator: ":")
            _ = try jvmTool("javac", ["-cp", appClasspath, "-d", "driver", "Driver.java"], root: root)
            let driverPath = root.appendingPathComponent("driver").path
            let run = try java(["-Xverify:all", "-cp", appClasspath + ":" + driverPath, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "colors\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedPrimitiveComposeStateUsesUnboxedAccessors() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let compose = try composeJVMFixture(root, stdlib: own)
            let provider = """
            package androidx.compose.runtime
            interface MutableState<T> { var value: T }
            interface MutableFloatState : MutableState<Float> {
                var floatValue: Float
                override var value: Float
                    get() = floatValue
                    set(value) { floatValue = value }
            }
            private class State(override var floatValue: Float) : MutableFloatState
            fun create(value: Float): MutableFloatState = State(value)
            """
            try provider.write(to: root.appendingPathComponent("State.kt"), atomically: true, encoding: .utf8)
            try """
            package androidx.compose.runtime
            interface SnapshotMutationPolicy<T>
            fun <T> mutableStateOf(value: T, policy: SnapshotMutationPolicy<T>? = null): MutableState<T> =
                object : MutableState<T> { override var value: T = value }
            """.write(to: root.appendingPathComponent("SnapshotState.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("state.jar")
            let compiled = try jvmTool("kotlinc", ["State.kt", "SnapshotState.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, compose.path, own.path]
            let source = """
            import androidx.compose.runtime.create
            fun main() {
                val state = create(2.0f)
                state.floatValue += 0.5f
                println(state.floatValue)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "2.5\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedComposeGetterRecognizesComposerAndChangeMask() throws {
        let method = JVMForeignMethod(
            owner: "fixture/InsetsKt", name: "getInset",
            descriptor: "(Lfixture/Insets;Landroidx/compose/runtime/Composer;I)I",
            parameters: [.reference("fixture/Insets", nullable: false),
                         .reference("androidx/compose/runtime/Composer", nullable: false), .int],
            result: .int, isStatic: true, isInterface: false, isAbstract: false,
            annotations: [JVMAnnotation(descriptor: "Landroidx/compose/runtime/Composable;", visible: false)]
        )
        #expect(method.composePropertyABI(hasReceiver: true))
        #expect(!method.composePropertyABI(hasReceiver: false))
        var ordinary = method
        ordinary.annotations = []
        #expect(!ordinary.composePropertyABI(hasReceiver: true))
    }
}
#endif

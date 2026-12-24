#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
}

extension JVMBackendTests {
    @Test
    func javaGlanceLookalikeRemainsAnOrdinaryStaticMethod() throws {
        try withWorkspace { root in
            let fixtures = [
                "Action.java": """
                package androidx.glance.action;
                public final class Action {
                    private final String marker;
                    public Action(String marker) { this.marker = marker; }
                    public String marker() { return marker; }
                }
                """,
                "ActionParameters.java": "package androidx.glance.action; public final class ActionParameters {}",
                "StartActivityActionKt.java": """
                package androidx.glance.action;
                public final class StartActivityActionKt {
                    public static Action actionStartActivity(ActionParameters parameters) {
                        return new Action("ordinary-java");
                    }
                }
                """,
            ]
            for (name, source) in fixtures {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "deps"] + fixtures.keys.sorted(), root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            _ = try jvmTool("jar", ["cf", "deps.jar", "-C", "deps", "."], root: root)
            let dependency = root.appendingPathComponent("deps.jar")
            let index = try JVMClasspathIndex.load([dependency.path])
            #expect(index.glanceActivityAction == nil)
            let source = """
            import androidx.glance.action.ActionParameters
            import androidx.glance.action.StartActivityActionKt
            fun main() {
                println(StartActivityActionKt.actionStartActivity(ActionParameters()).marker())
            }
            """
            let runtime = try m11Runtime()
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], mode: .jvmClass,
                                   classpath: [dependency.path] + runtime.components(separatedBy: ":"), mainClass: "HelloKt",
                                   expected: "ordinary-java\n", expectEmptyStderr: true)
        }
    }

    @Test
    func importedGlanceReifiedActivityActionUsesClassOverload() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let activity = """
            package android.app
            open class Activity
            """
            let provider = """
            package androidx.glance.action
            import android.app.Activity
            class ActionParameters(val value: String)
            class Action(val target: String)
            fun <T : Activity> actionStartActivity(
                activity: java.lang.Class<T>, parameters: ActionParameters = ActionParameters("default")
            ): Action = Action(activity.simpleName + ":" + parameters.value)
            inline fun <reified T : Activity> actionStartActivity(
                parameters: ActionParameters = ActionParameters("default")
            ): Action = actionStartActivity(T::class.java, parameters)
            """
            try activity.write(to: root.appendingPathComponent("Activity.kt"), atomically: true, encoding: .utf8)
            try provider.write(to: root.appendingPathComponent("StartActivityAction.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Activity.kt", "StartActivityAction.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import android.app.Activity
            import androidx.glance.action.ActionParameters
            import androidx.glance.action.actionStartActivity
            class MainActivity : Activity()
            fun main() {
                println(actionStartActivity<MainActivity>().target)
                println(actionStartActivity<MainActivity>(parameters = ActionParameters("explicit")).target)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "MainActivity:default\nMainActivity:explicit\n")
        }
    }
}

#endif

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func genericTrailingLambdasPreserveArgumentsAndReturns(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("genericTrailingLambdaGrammar.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("genericTrailingLambdaGrammar.out"), encoding: .utf8)
        try assertJVMOutput(source, expected: expected, mode: mode, runtimeClasspath: m11Runtime().components(separatedBy: ":"), useJarLauncher: false)
    }
}

extension JVMBackendTests {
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

extension JVMBackendTests {
    @Test
    func groupingEachCountToRunsAgainstOfficialAndOwnRuntime() throws {
        let source = #"""
        class FirstLetterGrouping(val values: List<String>) : Grouping<String, String> {
            override fun sourceIterator(): Iterator<String> = values.iterator()
            override fun keyOf(element: String): String = element.substring(0, 1)
        }

        fun main() {
            val grouping = FirstLetterGrouping(listOf("apple", "banana", "avocado"))
            val destination = mutableMapOf("a" to 10)
            val result = grouping.eachCountTo(destination)
            println(result)
            println(destination)
            println(result === destination)
        }
        """#

        try runRuntimeParity(source, expected: "{a=12, b=1}\n{a=12, b=1}\ntrue\n", mode: .jvmJar)
        
    }
}
#endif

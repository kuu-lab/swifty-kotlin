#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaBeanPropertiesAllowPlatformNullAndFunctionOverrides() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Widget {
                private String title;
                public String getTitle() { return title; }
                public void setTitle(String value) { title = value; }
                public interface Checkable {
                    boolean isChecked();
                    void setChecked(boolean value);
                }
            }
            """.write(to: root.appendingPathComponent("Widget.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Widget.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Widget

            class Control : Widget.Checkable {
                private var isChecked = false
                override fun isChecked(): Boolean = isChecked
                override fun setChecked(value: Boolean) {
                    isChecked = value
                }
            }
            fun main() {
                val widget = Widget()
                widget.title = "visible"
                println(widget.title)
                widget.title = null
                println(widget.title == null)
                val control: Widget.Checkable = Control()
                control.setChecked(true)
                println(control.isChecked())
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "visible\ntrue\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func javaSAMCallbacksPreservePlatformNullability() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public interface Listener<T> {
                void onEvent(T value, Events error);
            }
            """.write(to: root.appendingPathComponent("Listener.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public class Events {
                public void subscribe(Listener<Events> listener) {
                    listener.onEvent(this, null);
                    listener.onEvent(null, this);
                }
                public void subscribeFlag(Listener<Boolean> listener) {
                    listener.onEvent(true, null);
                    listener.onEvent(false, null);
                }
                @Override public String toString() { return "ready"; }
            }
            """.write(to: root.appendingPathComponent("Events.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Events.java", "Listener.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Events
            fun main() {
                Events().subscribe { value, error ->
                    if (error != null) {
                        println("offline")
                        println(value == null)
                    } else {
                        println(value)
                    }
                }
                Events().subscribeFlag { flag, _ ->
                    println(if (flag) "yes" else "no")
                }
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "ready\noffline\ntrue\nyes\nno\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif

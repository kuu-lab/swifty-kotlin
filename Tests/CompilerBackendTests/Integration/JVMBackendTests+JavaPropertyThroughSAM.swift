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

extension JVMBackendTests {
    @Test
    func javaIsNamedPropertiesFollowValueReturningAccessorContract() throws {
        try withWorkspace { root in
            try """
            package interop;
            public class Bean {
                private Boolean boxed;
                private boolean ready;
                public boolean isReady() { return ready; }
                public void setReady(boolean value) { ready = value; }
                private String text = "text";
                public Boolean isBoxed() { return boxed; }
                public void setBoxed(Boolean value) { boxed = value; }
                public String isText() { return text; }
                public void setText(String value) { text = value; }
                public int isCount() { return 3; }
                public void isVoid() {}
                public void getVoid() {}
            }
            """.write(to: root.appendingPathComponent("Bean.java"), atomically: true, encoding: .utf8)
            try """
            package genuine
            open class KotlinBean {
                fun isText(): String = "kotlin-method"
            }
            """.write(to: root.appendingPathComponent("KotlinBean.kt"), atomically: true, encoding: .utf8)
            try """
            package interop;
            public class JavaChild extends genuine.KotlinBean {}
            """.write(to: root.appendingPathComponent("JavaChild.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency, "Bean.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let kotlinc = try jvmTool("kotlinc", ["KotlinBean.kt", "-d", dependency], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")
            let child = try jvmTool("javac", ["--release", "8", "-cp", dependency, "-d", dependency, "JavaChild.java"], root: root)
            try #require(child.exitCode == 0, "\(child.stderr)")
            let classpath = [dependency] + (try m11Runtime()).components(separatedBy: ":")
            let source = """
            import interop.Bean
            import interop.JavaChild
            import genuine.KotlinBean
            fun main() {
             val bean = Bean()
             println(bean.isBoxed as Boolean?)
             bean.isBoxed = true
             println(bean.isBoxed as Boolean?)
             bean.isBoxed = null
             println(bean.isBoxed as Boolean?)
             println(bean.isText)
             bean.isText = "changed"
             println(bean.isText)
             println(bean.isCount)
             bean.isReady = true
             println(bean.isReady)
             bean.isVoid()
             bean.getVoid()
             println(KotlinBean().isText())
             println(JavaChild().isText())
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app-classes", mode: .jvmClass, classpath: classpath)
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path] + classpath).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == "null\ntrue\nnull\ntext\nchanged\n3\ntrue\nkotlin-method\nkotlin-method\n")

            let rejected = """
            import interop.Bean
            import interop.JavaChild
            import genuine.KotlinBean
            fun invalid(bean: Bean) { println(bean.isVoid); println(bean.void) }
            fun kotlinMethodOnly(bean: KotlinBean) { println(bean.isText) }
            fun inheritedKotlinMethodOnly(bean: JavaChild) { println(bean.isText) }
            """
            let (_, failure, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(failure != 0)
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0309" && $0.message.contains("isVoid") })
            #expect(errors.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("void") })
            #expect(errors.filter { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0309" && $0.message.contains("isText") }.count == 2)
        }
    }
}
#endif

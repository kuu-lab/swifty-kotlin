#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private var activityViewModelProviderSources: [(String, String)] {
        [
            ("kotlin/Metadata.java", """
            package kotlin;
            import java.lang.annotation.ElementType;
            import java.lang.annotation.Retention;
            import java.lang.annotation.RetentionPolicy;
            import java.lang.annotation.Target;
            @Retention(RetentionPolicy.RUNTIME)
            @Target(ElementType.TYPE)
            public @interface Metadata {
                int k() default 1;
                int[] mv() default {};
                String[] d1() default {};
                String[] d2() default {};
            }
            """),
            ("kotlin/Lazy.java", """
            package kotlin;
            public interface Lazy<T> {
                T getValue();
                boolean isInitialized();
            }
            """),
            ("kotlin/jvm/functions/Function0.java", """
            package kotlin.jvm.functions;
            public interface Function0<R> { R invoke(); }
            """),
            ("kotlin/reflect/KClass.java", """
            package kotlin.reflect;
            public interface KClass<T> {}
            """),
            ("kotlin/jvm/internal/Reflection.java", """
            package kotlin.jvm.internal;
            import kotlin.reflect.KClass;
            public final class Reflection {
                private Reflection() {}
                public static KClass<?> getOrCreateKotlinClass(Class<?> type) { return null; }
            }
            """),
            ("androidx/lifecycle/ViewModel.java", """
            package androidx.lifecycle;
            public class ViewModel {
                private final String label;
                public ViewModel(String label) { this.label = label; }
                public String getLabel() { return label; }
            }
            """),
            ("androidx/lifecycle/ViewModelStore.java", """
            package androidx.lifecycle;
            public class ViewModelStore {}
            """),
            ("androidx/lifecycle/ViewModelProvider.java", """
            package androidx.lifecycle;
            public final class ViewModelProvider {
                private ViewModelProvider() {}
                public interface Factory { ViewModel create(); }
            }
            """),
            ("androidx/activity/ComponentActivity.java", """
            package androidx.activity;
            import androidx.lifecycle.ViewModelProvider;
            import androidx.lifecycle.ViewModelStore;
            public class ComponentActivity {
                private final String defaultLabel;
                private final ViewModelStore store = new ViewModelStore();
                private final ViewModelProvider.Factory factory = new ViewModelProvider.Factory() {
                    @Override public androidx.lifecycle.ViewModel create() {
                        return new androidx.lifecycle.ViewModel("default:" + defaultLabel);
                    }
                };
                public ComponentActivity(String defaultLabel) { this.defaultLabel = defaultLabel; }
                public ViewModelStore getViewModelStore() { return store; }
                public ViewModelProvider.Factory getDefaultViewModelProviderFactory() { return factory; }
            }
            """),
            ("androidx/activity/ActivityViewModelLazyKt.java", """
            package androidx.activity;
            import kotlin.Lazy;
            import kotlin.Metadata;
            import kotlin.jvm.functions.Function0;
            @Metadata(k = 2, mv = {1, 9, 0})
            public final class ActivityViewModelLazyKt {
                private ActivityViewModelLazyKt() {}
                public static Lazy viewModels(ComponentActivity activity, Function0 factoryProducer) { return null; }
            }
            """),
            ("androidx/activity/ActivityViewModelLazyKt$viewModels$1.java", """
            package androidx.activity;
            import androidx.lifecycle.ViewModelStore;
            import kotlin.jvm.functions.Function0;
            public final class ActivityViewModelLazyKt$viewModels$1 implements Function0 {
                private final ComponentActivity activity;
                public ActivityViewModelLazyKt$viewModels$1(ComponentActivity activity) { this.activity = activity; }
                @Override public ViewModelStore invoke() { return activity.getViewModelStore(); }
            }
            """),
            ("androidx/activity/ActivityViewModelLazyKt$viewModels$factoryPromise$1.java", """
            package androidx.activity;
            import androidx.lifecycle.ViewModelProvider;
            import kotlin.jvm.functions.Function0;
            public final class ActivityViewModelLazyKt$viewModels$factoryPromise$1 implements Function0 {
                private final ComponentActivity activity;
                public ActivityViewModelLazyKt$viewModels$factoryPromise$1(ComponentActivity activity) { this.activity = activity; }
                @Override public ViewModelProvider.Factory invoke() { return activity.getDefaultViewModelProviderFactory(); }
            }
            """),
            ("androidx/lifecycle/ViewModelLazy.java", """
            package androidx.lifecycle;
            import kotlin.Lazy;
            import kotlin.jvm.functions.Function0;
            import kotlin.reflect.KClass;
            public final class ViewModelLazy implements Lazy {
                private final Function0 storeProducer;
                private final Function0 factoryProducer;
                public ViewModelLazy(KClass modelClass, Function0 storeProducer, Function0 factoryProducer) {
                    this.storeProducer = storeProducer;
                    this.factoryProducer = factoryProducer;
                }
                @Override public Object getValue() {
                    storeProducer.invoke();
                    return ((ViewModelProvider.Factory) factoryProducer.invoke()).create();
                }
                @Override public boolean isInitialized() { return false; }
            }
            """),
        ]
    }

    private func buildActivityViewModelProvider(root: URL) throws -> URL {
        let sources = activityViewModelProviderSources
        for (path, content) in sources {
            let file = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: file, atomically: true, encoding: .utf8)
        }
        let classes = root.appendingPathComponent("provider-classes", isDirectory: true)
        try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
        let compiled = try jvmTool("javac", ["--release", "8", "-d", classes.path] + sources.map(\.0), root: root)
        try #require(compiled.exitCode == 0, "\(compiled.stderr)")
        let provider = root.appendingPathComponent("provider.jar")
        let archived = try jvmTool("jar", ["cf", provider.path, "-C", classes.path, "."], root: root)
        try #require(archived.exitCode == 0, "\(archived.stderr)")
        return provider
    }

    @Test
    func compatibleActivityViewModelFacadeIsAcceptedFromRealClasspath() throws {
        try withWorkspace { root in
            let provider = try buildActivityViewModelProvider(root: root)
            let index = try JVMClasspathIndex.load([provider.path])
            typealias ViewModel = JVMAndroidXActivityViewModel
            let facade = try #require(index.classes[ViewModel.facade])
            #expect(facade.isKotlinFileFacade == true)
            #expect(facade.methods.contains { $0.isStatic && ViewModel.isEntry(owner: $0.owner, name: $0.name, descriptor: $0.descriptor) })
            let plan = LeanAndroidXActivityViewModelPlanner.classpathPlan(
                facade: index.classes[ViewModel.facade],
                storeProducer: index.hierarchyClassInfo(ViewModel.storeProducer),
                defaultFactoryProducer: index.hierarchyClassInfo(ViewModel.defaultFactoryProducer),
                lazyModel: index.hierarchyClassInfo(ViewModel.lazyModel)
            )
            #expect(plan.compatible)
            #expect(plan.rejection == .none)
        }
    }

    @Test
    func importedActivityViewModelPreservesProvidedNullAndDefaultFactorySemantics() throws {
        try withWorkspace { root in
            let provider = try buildActivityViewModelProvider(root: root)
            let classpath = [provider.path]
            let source = """
            import androidx.activity.ComponentActivity
            import androidx.activity.viewModels
            import androidx.lifecycle.ViewModel
            import androidx.lifecycle.ViewModelProvider

            fun main() {
                val activity = ComponentActivity("defaulted")
                println(activity.viewModels<ViewModel>().value.label)
                println(activity.viewModels<ViewModel>(null).value.label)
                val custom = object : ViewModelProvider.Factory {
                    override fun create(): ViewModel = ViewModel("custom")
                }
                println(activity.viewModels<ViewModel>(factoryProducer = { custom }).value.label)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "default:defaulted\ndefault:defaulted\ncustom\n")
        }
    }

    @Test
    func plainJavaActivityViewModelFacadeRetainsOrdinaryLazyCallback() throws {
        try withWorkspace { root in
            try """
            package androidx.activity;
            public class ComponentActivity {}
            """.write(to: root.appendingPathComponent("ComponentActivity.java"), atomically: true, encoding: .utf8)
            try """
            package androidx.activity;
            public final class ActivityViewModelLazyKt {
                public static kotlin.Lazy<String> viewModels(ComponentActivity activity, kotlin.jvm.functions.Function0<?> factory) {
                    return kotlin.LazyKt.lazy(() -> "java-activity-viewmodel:" + factory.invoke());
                }
            }
            """.write(to: root.appendingPathComponent("ActivityViewModelLazyKt.java"), atomically: true, encoding: .utf8)
            let officialRuntime = try m11Runtime()
            let ownRuntime = try ownStdlibLibrary().path
            let classes = root.appendingPathComponent("java-classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-cp", officialRuntime, "-d", classes, "ComponentActivity.java", "ActivityViewModelLazyKt.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")

            let source = """
            import androidx.activity.ComponentActivity
            import androidx.activity.ActivityViewModelLazyKt
            fun main() {
                var calls = 0
                val deferred = ActivityViewModelLazyKt.viewModels(ComponentActivity()) { calls += 1; "callback" }
                println(calls)
                println(deferred.value)
                println(deferred.value)
                println(calls)
            }
            """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app-classes", mode: .jvmClass, classpath: [classes, ownRuntime])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            for runtime in [officialRuntime, ownRuntime] {
                let run = try java(["-Xverify:all", "-cp", [app.path, classes, runtime].joined(separator: ":"), "MainKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == "0\njava-activity-viewmodel:callback\njava-activity-viewmodel:callback\n1\n")
            }
        }
    }
}
#endif

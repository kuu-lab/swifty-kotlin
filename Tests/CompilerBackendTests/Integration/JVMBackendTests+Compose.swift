#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func describedComposableCallbacksPreserveLogicalAndPhysicalTypes() throws {
        try withWorkspace { root in
            let dependency = try composeJVMFixture(root)
            let runtime = try m11Runtime().components(separatedBy: ":")
            let source = root.appendingPathComponent("SignatureProbe.kt")
            try """
                import androidx.compose.runtime.Composable
                @Composable fun direct(content: @Composable () -> Unit) {}
                @Composable fun withArg(content: @Composable (String) -> String) {}
                @Composable fun receiver(content: @Composable String.() -> Unit) {}
                @Composable fun ordinary(content: () -> Unit) {}
                @Composable @JvmSuppressWildcards fun suppress(content: @Composable () -> Unit) {}
                """.write(to: source, atomically: true, encoding: .utf8)
            let frontend = CompilerDriver().runFrontend(options: CompilerOptions(
                moduleName: "SignatureProbe", inputs: [source.path], outputPath: root.appendingPathComponent("unused.jar").path,
                emit: .jvmJar, target: .hostDefault(), jvmClasspath: [dependency.path] + runtime
            ))
            // The broader argument and receiver callback shapes are still
            // rejected at source admission; describe their physical shapes
            // separately without extending the admitted zero-argument route.
            #expect(frontend.diagnostics.filter { $0.severity == .error }.map(\.message) == [
                "JVM @Composable supports ordinary top-level functions with at most ten parameters and without vararg parameters."
            ])
            let context = frontend.context
            let sema = try #require(context.sema)
            let ast = try #require(context.ast)
            let builder = try JVMProgramBuilder(context: context)
            let suffix = "L" + JVMCompose.composer + ";I)V"
            let hidden = "-L" + JVMCompose.composer + ";-Ljava/lang/Integer;"
            let expected: [String: (arity: Int, generic: String, composable: Bool)] = [
                "direct": (2, "(Lkotlin/jvm/functions/Function2<" + hidden + "Lkotlin/Unit;>;" + suffix, true),
                "withArg": (3, "(Lkotlin/jvm/functions/Function3<-Ljava/lang/String;" + hidden + "Ljava/lang/String;>;" + suffix, true),
                "receiver": (3, "(Lkotlin/jvm/functions/Function3<-Ljava/lang/String;" + hidden + "Lkotlin/Unit;>;" + suffix, true),
                "ordinary": (0, "(Lkotlin/jvm/functions/Function0<+Lkotlin/Unit;>;" + suffix, false),
                "suppress": (2, "(Lkotlin/jvm/functions/Function2<L" + JVMCompose.composer + ";Ljava/lang/Integer;Lkotlin/Unit;>;" + suffix, true),
            ]

            var functions: [JVMFunction] = []
            for (id, symbol) in sema.bindings.declSymbols {
                guard case let .funDecl(declaration) = ast.arena.decl(id),
                      context.sourceManager.origin(of: declaration.range.start.file) == .user,
                      let signature = sema.symbols.functionSignature(for: symbol),
                      sema.composableFunctions.contains(symbol) else { continue }
                let name = context.interner.resolve(declaration.name)
                let contract = try #require(expected[name])
                let parameter = try #require(signature.valueParameterSymbols.first)
                #expect(sema.composableFunctionParameters.contains(parameter) == contract.composable)
                if name == "withArg" || name == "receiver" {
                    #expect(throws: JVMFrontendError.self) {
                        try builder.functionReference(declaration, symbol: symbol, member: false, allowComposable: true)
                    }
                }
                let carrier = JVMValueType.reference("kotlin/jvm/functions/Function" + String(contract.arity), nullable: false)
                let physical = [carrier] + JVMCompose.suffix
                let reference = JVMFunctionReference(name: name, parameters: physical, result: .unit)
                if name != "withArg" && name != "receiver" {
                    let admitted = try builder.functionReference(declaration, symbol: symbol, member: false, allowComposable: true)
                    #expect(admitted.descriptor == reference.descriptor)
                }
                var function = JVMFunction(reference: reference, isPrivate: false,
                    locals: physical.enumerated().map { JVMValue(slot: $0.offset, type: $0.element) },
                    parameterCount: physical.count, instructions: [.returnValue(nil)],
                    parameterNames: ["content"], isInternal: false)
                function.access = 0x0009
                function.checksParameters = false
                builder.jvmComposableFunctions.insert(symbol)
                if name == "direct" {
                    var wrong = function
                    wrong.reference = JVMFunctionReference(name: name,
                        parameters: [.reference("kotlin/jvm/functions/Function0", nullable: false)] + JVMCompose.suffix,
                        result: .unit)
                    #expect(throws: JVMFrontendError.self) {
                        try builder.describe(wrong, signature: signature, parameters: declaration.typeParams,
                                             sourceDeclaration: (symbol, declaration))
                    }
                }
                let described = try builder.describe(function, signature: signature, parameters: declaration.typeParams,
                    sourceDeclaration: (symbol, declaration))
                #expect(described.reference.descriptor == reference.descriptor)
                #expect(described.genericSignature == contract.generic)
                functions.append(described)
            }
            #expect(Set(functions.map { $0.reference.name }) == Set(expected.keys))

            // Explicitly unsupported semantic shapes must not produce a
            // physical carrier plan, independently of source admission.
            let unsupported = [
                FunctionType(params: [], returnType: sema.types.unitType, nullability: .nullable),
                FunctionType(params: [], returnType: sema.types.unitType, isSuspend: true),
                FunctionType(contextReceivers: [sema.types.stringType], params: [], returnType: sema.types.unitType),
                FunctionType(params: [], returnType: sema.types.anyType),
                FunctionType(params: Array(repeating: sema.types.stringType, count: 21), returnType: sema.types.unitType),
            ]
            for type in unsupported {
                #expect(builder.composeCallbackCarrier(sema.types.make(.functionType(type))) == nil)
            }

            let program = JVMProgram(internalClassName: "fixture/SignatureProbeKt", sourceFileName: "SignatureProbe.kt",
                functions: functions.sorted { $0.reference.name < $1.reference.name }, hasMain: false, moduleName: "SignatureProbe")
            let bytes = try JVMClassFile.emit(program, classIndex: JVMClassFile.ClassIndex(program))
            var reader = JVMClassReader(bytes: Array(bytes))
            let info = try reader.read()
            let annotation = try #require(info.annotations.first { $0.descriptor == "Lkotlin/Metadata;" })
            let metadata = try #require(try JVMKotlinClassMetadata.read(annotation))
            for (name, contract) in expected {
                let physical = try #require(info.methods.first { $0.name == name })
                #expect(physical.descriptor == "(Lkotlin/jvm/functions/Function" + String(contract.arity) + ";" + suffix)
                #expect(physical.genericSignature == contract.generic)
                let logical = try #require(metadata.functions.first { $0.name == name })
                let parameter = try #require(logical.parameters.first)
                guard case let .function(values, _, receiver, nullable, suspend, contexts, composable) = parameter.type else {
                    Issue.record("Expected structured source callback for \(name)")
                    continue
                }
                #expect(composable == contract.composable)
                #expect(values.count == (name == "withArg" ? 1 : 0))
                #expect((receiver != nil) == (name == "receiver"))
                #expect(!nullable && !suspend && contexts.isEmpty)
            }

            let classes = root.appendingPathComponent("signature-classes/fixture", isDirectory: true)
            try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
            try bytes.write(to: classes.appendingPathComponent("SignatureProbeKt.class"))
            let driver = """
                import java.lang.reflect.*;
                public final class SignatureReflection {
                    public static void main(String[] args) throws Exception {
                        for (Method method : Class.forName("fixture.SignatureProbeKt").getDeclaredMethods()) {
                            Type generic = method.getGenericParameterTypes()[0];
                            if (!(generic instanceof ParameterizedType)
                                || !((ParameterizedType) generic).getRawType().equals(method.getParameterTypes()[0]))
                                throw new AssertionError(method.getName());
                        }
                        System.out.println("signature");
                    }
                }
                """
            try driver.write(to: root.appendingPathComponent("SignatureReflection.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["-d", "driver", "SignatureReflection.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = ([root.appendingPathComponent("signature-classes").path, root.appendingPathComponent("driver").path,
                dependency.path] + runtime).joined(separator: ":")
            let run = try java(["-Xverify:all", "-cp", classpath, "SignatureReflection"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "signature\n")
            #expect(run.stderr.isEmpty)
        }
    }

    @Test
    func admittedSourceComposableCallbackRoundTripsThroughProducer() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")
            let stdlib = URL(fileURLWithPath: try #require(runtime.first))
            let dependency = try composeJVMFixture(root, stdlib: stdlib)
            let classpath = [dependency.path] + runtime
            let producer = """
                package producer
                import androidx.compose.runtime.Composable
                @Composable fun invokeContent(content: @Composable () -> Unit) { content() }
                """
            let consumer = """
                import androidx.compose.runtime.Composable
                import androidx.compose.runtime.currentComposer
                import androidx.compose.ui.platform.ComposeView
                import fixture.Bridge
                import producer.invokeContent
                @Composable fun forward(content: @Composable () -> Unit) {
                    ComposeView().setContent { invokeContent(content) }
                }
                @Composable fun screen() {
                    val label = "rendered"
                    forward {
                        println(label)
                        Bridge.depth(currentComposer)
                    }
                }
                """
            let driver = """
                public final class Driver {
                    public static void main(String[] args) {
                        ScreenKt.screen(fixture.Bridge.COMPOSER, 0);
                    }
                }
                """
            try driver.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            for mode: EmitMode in [.jvmClass, .jvmJar] {
                let suffix = mode == .jvmClass ? "-classes" : ".jar"
                let (library, producerExit, producerDiagnostics) = try m22Build(
                    root: root, sources: [("Library.kt", producer)], name: "producer" + suffix,
                    mode: mode, classpath: classpath)
                try #require(producerExit == 0, "\(producerDiagnostics.map(\.message))")
                let producerCP = ([library.path] + classpath).joined(separator: ":")
                let physical = try jvmTool("javap", ["-classpath", producerCP, "-s", "-v", "producer.LibraryKt"], root: root)
                try #require(physical.exitCode == 0, "\(physical.stderr)")
                #expect(physical.stdout.contains("(Lkotlin/jvm/functions/Function2;Landroidx/compose/runtime/Composer;I)V"))
                #expect(physical.stdout.contains("Lkotlin/jvm/functions/Function2<-Landroidx/compose/runtime/Composer;-Ljava/lang/Integer;Lkotlin/Unit;>;"))
                let (app, consumerExit, consumerDiagnostics) = try m22Build(
                    root: root, sources: [("Screen.kt", consumer)], name: "consumer" + suffix,
                    mode: mode, classpath: [library.path] + classpath)
                try #require(consumerExit == 0, "\(consumerDiagnostics.map(\.message))")
                let executionCP = [app.path, producerCP].joined(separator: ":")
                let compiled = try jvmTool("javac", ["-cp", executionCP, "-d", "driver", "Driver.java"], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let run = try java(["-Xverify:all", "-cp", executionCP + ":" + root.appendingPathComponent("driver").path, "Driver"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == "rendered\n")
            }
            let excluded = [
                "@Composable fun reject(content: @Composable (String) -> Unit) {}",
                "@Composable fun reject(content: @Composable String.() -> Unit) {}",
                "@Composable fun reject(content: (@Composable () -> Unit)?) {}",
                "@Composable fun reject(content: @Composable suspend () -> Unit) {}",
                "@Composable fun <T> reject(content: @Composable () -> Unit, value: T) {}",
                "@Composable fun reject(content: @Composable () -> Unit, value: Int = 0) {}",
                "@Composable fun reject(content: @Composable () -> Unit, vararg values: Int) {}",
                "@Composable inline fun reject(content: @Composable () -> Unit) {}",
                "@Composable fun String.reject(content: @Composable () -> Unit) {}",
                "context(c: String) @Composable fun reject(content: @Composable () -> Unit) {}",
            ]
            for (index, declaration) in excluded.enumerated() {
                let (_, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Reject.kt", "import androidx.compose.runtime.Composable\n" + declaration)],
                    name: "reject-\(index).jar", classpath: classpath)
                #expect(exit != 0, "\(declaration)")
                #expect(diagnostics.contains { $0.severity == .error })
            }
        }
    }

    @Test
    func jvmComposableCallsThreadComposerAndCloseGroups() throws {
        try withWorkspace { root in
            let dependencies = try composeJVMFixture(root)
            let source = """
                import androidx.compose.runtime.Composable
                import androidx.compose.runtime.ReadOnlyComposable
                import androidx.compose.runtime.currentComposer as composer
                import fixture.Bridge

                @Composable private fun Leaf(value: Int) { Bridge.record(composer, value) }

                @Composable fun Root(which: Int) {
                    if (which == 0) return
                    if (which == 1) Leaf(1) else Leaf(2)
                }

                @Composable @ReadOnlyComposable fun ReadOnly(): Int = Bridge.depth(composer)
                @Composable fun ReadOnlyCaller(): Int = ReadOnly()
                """
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Screen.kt", source)], name: "app.jar", classpath: [dependencies.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let classpath = app.path + ":" + dependencies.path
            let bytecode = try javap(["-v", "-p", "-classpath", classpath, "ScreenKt"])
            #expect(bytecode.stdout.contains("(ILandroidx/compose/runtime/Composer;I)V"))
            #expect(bytecode.stdout.contains("RuntimeInvisibleAnnotations:"))
            #expect(bytecode.stdout.contains("androidx.compose.runtime.Composable"))

            let driver = """
                import fixture.Bridge;
                public final class Driver {
                    public static void main(String[] args) {
                        ScreenKt.Root(0, Bridge.COMPOSER, 0);
                        Bridge.checkClosed(1);
                        ScreenKt.Root(1, Bridge.COMPOSER, 0);
                        Bridge.checkClosed(3);
                        int firstSite = Bridge.keys[1];
                        ScreenKt.Root(2, Bridge.COMPOSER, 0);
                        Bridge.checkClosed(3);
                        if (firstSite == Bridge.keys[1]) throw new AssertionError("call sites share a key");
                        if (ScreenKt.ReadOnly(Bridge.COMPOSER, 0) != 0) throw new AssertionError("read-only call opened a group");
                        Bridge.checkClosed(0);
                        if (ScreenKt.ReadOnlyCaller(Bridge.COMPOSER, 0) != 1) throw new AssertionError("read-only nested call opened a group");
                        Bridge.checkClosed(1);
                    }
                }
                """
            try driver.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", classpath, "-d", "driver", "Driver.java"], root: root)
            let run = try java(["-Xverify:all", "-cp", classpath + ":" + root.appendingPathComponent("driver").path, "Driver"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "1\n2\n")
        }
    }

    @Test
    func jvmComposableDefaultArgumentsUseTheActiveComposerAndMask() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependencies = try composeJVMFixture(root)
            let source = """
                import androidx.compose.runtime.Composable

                @Composable private fun title(): String {
                    println("default")
                    return "session"
                }

                @Composable fun Screen(name: String = title(), count: Int = name.length) {
                    println(name + count)
                }

                @Composable fun Root() {
                    Screen(count = 2)
                    Screen(name = "explicit")
                    Screen("full", 3)
                }
                """
            let classpath = [dependencies.path, stdlib.path]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Screen.kt", source)], name: "app.jar", classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let appClasspath = ([app.path] + classpath).joined(separator: ":")
            let bytecode = try javap(["-p", "-s", "-classpath", appClasspath, "ScreenKt"])
            #expect(bytecode.stdout.contains("(Ljava/lang/String;ILandroidx/compose/runtime/Composer;II)V"))
            #expect(!bytecode.stdout.contains("Screen$default"))

            let driver = """
                import fixture.Bridge;
                public final class Driver {
                    public static void main(String[] args) {
                        ScreenKt.Root(Bridge.COMPOSER, 0);
                        Bridge.checkClosed(9);
                        ScreenKt.Screen(null, 0, Bridge.COMPOSER, 0, 3);
                        Bridge.checkClosed(3);
                    }
                }
                """
            try driver.write(to: root.appendingPathComponent("Driver.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", appClasspath, "-d", "driver", "Driver.java"], root: root)
            let run = try java([
                "-Xverify:all", "-cp", appClasspath + ":" + root.appendingPathComponent("driver").path, "Driver"
            ])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "default\nsession2\nexplicit8\nfull3\ndefault\nsession7\n")

            let (_, rejected, errors) = try m22Build(
                root: root, sources: [("Bad.kt", """
                    import androidx.compose.runtime.Composable
                    @Composable fun value(): Int = 1
                    fun bad(input: Int = value()) {}
                    """)], name: "bad.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0493" })
        }
    }

    @Test
    func jvmComposeViewWrapsKotlinContent() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependencies = try composeJVMFixture(root, stdlib: stdlib)
            let source = """
                import androidx.compose.foundation.text.BasicText
                import androidx.compose.runtime.Composable
                import androidx.compose.ui.platform.ComposeView
                import fixture.Bridge

                @Composable private fun Screen(text: String) { BasicText(text) }

                fun main() {
                    val text = "Kotlin Compose"
                    val view = ComposeView()
                    view.setContent { Screen(text) }
                    view.setContent(7)
                    Bridge.checkClosed(3)
                }
                """
            let classpath = [dependencies.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "Kotlin Compose\nordinary:7\n")
        }
    }

    @Test
    func jvmComposeColumnAndButtonReceiveScopedContent() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependencies = try composeJVMFixture(root, stdlib: stdlib)
            let source = """
                import androidx.compose.foundation.layout.Column
                import androidx.compose.material3.Button
                import androidx.compose.runtime.currentComposer
                import androidx.compose.ui.platform.ComposeView
                import fixture.Bridge

                fun main() {
                    var clicks = 0
                    ComposeView().setContent {
                        Column {
                            println(this.columnLabel())
                            Button(content = {
                                println(this.buttonLabel())
                                println(Bridge.depth(currentComposer))
                            }, onClick = { clicks += 1 })
                        }
                    }
                    Bridge.checkClosed(2)
                    println(clicks)
                }
                """
            let classpath = [dependencies.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "column\nbutton\n2\n1\n")
        }
    }

    @Test
    func jvmLazyComposeTypesIncludeErasedCallbackParameters() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let compose = try composeJVMFixture(root)
            try """
            package androidx.compose.ui.layout
            class Measured {
                fun size(): Int = 42
            }
            """.write(to: root.appendingPathComponent("Measured.kt"), atomically: true, encoding: .utf8)
            try """
            package androidx.compose.foundation.layout
            import androidx.compose.ui.layout.Measured
            class LayoutScope {
                fun measure(block: (Measured) -> Int): Int = block(Measured())
            }
            """.write(to: root.appendingPathComponent("LayoutScope.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("layout.jar")
            let compiled = try jvmTool("kotlinc", ["Measured.kt", "LayoutScope.kt", "-d", dependency.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [compose.path, dependency.path, stdlib.path]
            let source = """
            import androidx.compose.foundation.layout.LayoutScope
            fun main() {
                println(LayoutScope().measure { value -> value.size() })
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "42\n")
        }
    }

    func composeJVMFixture(_ root: URL, stdlib: URL? = nil) throws -> URL {
        var sources = [
            "Composable.java": """
                package androidx.compose.runtime;
                import java.lang.annotation.*;
                @Retention(RetentionPolicy.CLASS) @Target({ElementType.METHOD, ElementType.TYPE_USE})
                public @interface Composable {}
                """,
            "Composer.java": """
                package androidx.compose.runtime;
                public interface Composer {
                    void startReplaceableGroup(int key);
                    void endReplaceableGroup();
                }
                """,
            "ReadOnlyComposable.java": """
                package androidx.compose.runtime;
                import java.lang.annotation.*;
                @Retention(RetentionPolicy.CLASS) @Target(ElementType.METHOD)
                public @interface ReadOnlyComposable {}
                """,
            "ComposablesKt.java": """
                package androidx.compose.runtime;
                public class ComposablesKt {
                    public static Composer getCurrentComposer(Composer composer, int changed) {
                        throw new AssertionError("currentComposer must be lowered");
                    }
                }
                """,
            "Bridge.java": """
                package fixture;
                import androidx.compose.runtime.Composer;
                public class Bridge {
                    private static int depth;
                    private static int groups;
                    public static int[] keys = new int[8];
                    public static final Composer COMPOSER = new Composer() {
                        public void startReplaceableGroup(int key) { keys[depth++] = key; groups++; }
                        public void endReplaceableGroup() { depth--; }
                    };
                    public static void checkClosed(int expected) {
                        if (depth != 0 || groups != expected) throw new AssertionError("unbalanced groups");
                        groups = 0;
                    }
                    public static void record(Composer composer, int value) {
                        if (composer != COMPOSER || depth != 3) throw new AssertionError("wrong composer");
                        System.out.println(value);
                    }
                    public static int depth(Composer composer) {
                        if (composer != COMPOSER) throw new AssertionError("wrong composer");
                        return depth;
                    }
                }
                """,
        ]
        if stdlib != nil {
            sources.merge(composeUIFixtureSources) { _, new in new }
        }
        for (name, source) in sources {
            try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let classpath = stdlib.map { ["-cp", $0.path] } ?? []
        _ = try jvmTool("javac", ["--release", "8", "-d", "dependencies"] + classpath + sources.keys.sorted(), root: root)
        if stdlib != nil {
            // Java source cannot spell a Kotlin value-class-mangled JVM method name.
            let path = root.appendingPathComponent("dependencies/androidx/compose/foundation/text/BasicTextKt.class")
            var bytes = try Data(contentsOf: path)
            let name = try #require(bytes.range(of: Data("BasicText_VhcvRP8".utf8)))
            bytes.replaceSubrange(name, with: Data("BasicText-VhcvRP8".utf8))
            try bytes.write(to: path)
        }
        _ = try jvmTool("jar", ["cf", "dependencies.jar", "-C", "dependencies", "."], root: root)
        return root.appendingPathComponent("dependencies.jar")
    }

    private var composeUIFixtureSources: [String: String] {
        [
            "ComposableLambda.java": """
                package androidx.compose.runtime.internal;
                import androidx.compose.runtime.Composer;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function2;
                import kotlin.jvm.functions.Function3;
                public interface ComposableLambda extends Function2<Composer, Integer, Unit>, Function3<Object, Composer, Integer, Unit> {}
                """,
            "ComposableLambdaKt.java": """
                package androidx.compose.runtime.internal;
                import androidx.compose.runtime.Composer;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function2;
                import kotlin.jvm.functions.Function3;
                public class ComposableLambdaKt {
                    @SuppressWarnings("unchecked")
                    public static ComposableLambda composableLambdaInstance(int key, boolean tracked, Object body) {
                        if (!tracked) throw new AssertionError("untracked content");
                        return new ComposableLambda() {
                            public Unit invoke(Composer composer, Integer changed) {
                                return ((Function2<Composer, Integer, Unit>) body).invoke(composer, changed);
                            }
                            public Unit invoke(Object scope, Composer composer, Integer changed) {
                                return ((Function3<Object, Composer, Integer, Unit>) body).invoke(scope, composer, changed);
                            }
                        };
                    }
                }
                """,
            "ComposeView.java": """
                package androidx.compose.ui.platform;
                import androidx.compose.runtime.Composer;
                import androidx.compose.runtime.internal.ComposableLambda;
                import fixture.Bridge;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function2;
                public class ComposeView {
                    public void setContent(Function2<? super Composer, ? super Integer, Unit> content) {
                        if (!(content instanceof ComposableLambda)) throw new AssertionError("missing Compose wrapper");
                        if (content.invoke(Bridge.COMPOSER, 0) != Unit.INSTANCE) throw new AssertionError("missing Unit");
                    }
                    public void setContent(int value) {
                        System.out.println("ordinary:" + value);
                    }
                    public void setViewCompositionStrategy(ViewCompositionStrategy strategy) {}
                }
                """,
            "ViewCompositionStrategy.java": """
                package androidx.compose.ui.platform;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function0;
                public interface ViewCompositionStrategy {
                    Function0<Unit> installFor(ComposeView view);
                }
                """,
            "BasicTextKt.java": """
                package androidx.compose.foundation.text;
                import androidx.compose.runtime.Composer;
                import androidx.compose.ui.Modifier;
                import androidx.compose.ui.graphics.ColorProducer;
                import androidx.compose.ui.text.TextStyle;
                import fixture.Bridge;
                import kotlin.jvm.functions.Function1;
                public class BasicTextKt {
                    public static void BasicText_VhcvRP8(String text, Modifier modifier, TextStyle style, Function1 callback,
                            int overflow, boolean softWrap, int maxLines, int minLines, ColorProducer color,
                            Composer composer, int changed, int defaults) {
                        int depth = Bridge.depth(composer);
                        if (depth != 3 || changed != 0 || defaults != 0x1FE)
                            throw new AssertionError("depth=" + depth + ", changed=" + changed + ", defaults=" + defaults);
                        if (modifier != null || style != null || callback != null || overflow != 0 || softWrap
                                || maxLines != 0 || minLines != 0 || color != null)
                            throw new AssertionError("incorrect default placeholders");
                        System.out.println(text);
                    }
                }
                """,
            "Modifier.java": "package androidx.compose.ui; public interface Modifier {}",
            "TextStyle.java": "package androidx.compose.ui.text; public class TextStyle {}",
            "ColorProducer.java": "package androidx.compose.ui.graphics; public interface ColorProducer {}",
            "ColumnScope.java": "package androidx.compose.foundation.layout; public interface ColumnScope { String columnLabel(); }",
            "RowScope.java": "package androidx.compose.foundation.layout; public interface RowScope { String buttonLabel(); }",
            "Arrangement.java": "package androidx.compose.foundation.layout; public class Arrangement { public interface Vertical {} }",
            "Alignment.java": "package androidx.compose.ui; public class Alignment { public interface Horizontal {} }",
            "Shape.java": "package androidx.compose.ui.graphics; public interface Shape {}",
            "ButtonColors.java": "package androidx.compose.material3; public class ButtonColors {}",
            "ButtonElevation.java": "package androidx.compose.material3; public class ButtonElevation {}",
            "BorderStroke.java": "package androidx.compose.foundation; public class BorderStroke {}",
            "PaddingValues.java": "package androidx.compose.foundation.layout; public interface PaddingValues {}",
            "MutableInteractionSource.java": "package androidx.compose.foundation.interaction; public interface MutableInteractionSource {}",
            "ColumnKt.java": """
                package androidx.compose.foundation.layout;
                import androidx.compose.runtime.Composer;
                import androidx.compose.runtime.internal.ComposableLambda;
                import androidx.compose.ui.Alignment;
                import androidx.compose.ui.Modifier;
                import fixture.Bridge;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function3;
                public class ColumnKt {
                    public static void Column(Modifier modifier, Arrangement.Vertical vertical, Alignment.Horizontal horizontal,
                            Function3<? super ColumnScope, Composer, Integer, Unit> content, Composer composer, int changed, int defaults) {
                        if (modifier != null || vertical != null || horizontal != null || defaults != 7
                                || changed != 0 || Bridge.depth(composer) != 1 || !(content instanceof ComposableLambda))
                            throw new AssertionError("incorrect Column call");
                        ColumnScope scope = () -> "column";
                        content.invoke(scope, composer, changed);
                    }
                }
                """,
            "ButtonKt.java": """
                package androidx.compose.material3;
                import androidx.compose.foundation.BorderStroke;
                import androidx.compose.foundation.interaction.MutableInteractionSource;
                import androidx.compose.foundation.layout.PaddingValues;
                import androidx.compose.foundation.layout.RowScope;
                import androidx.compose.runtime.Composer;
                import androidx.compose.runtime.internal.ComposableLambda;
                import androidx.compose.ui.Modifier;
                import androidx.compose.ui.graphics.Shape;
                import fixture.Bridge;
                import kotlin.Unit;
                import kotlin.jvm.functions.Function0;
                import kotlin.jvm.functions.Function3;
                public class ButtonKt {
                    public static void Button(Function0<Unit> onClick, Modifier modifier, boolean enabled, Shape shape,
                            ButtonColors colors, ButtonElevation elevation, BorderStroke border, PaddingValues padding,
                            MutableInteractionSource interaction, Function3<? super RowScope, Composer, Integer, Unit> content,
                            Composer composer, int changed, int defaults) {
                        if (modifier != null || enabled || shape != null || colors != null || elevation != null || border != null
                                || padding != null || interaction != null || defaults != 0x1FE
                                || changed != 0 || Bridge.depth(composer) != 2 || !(content instanceof ComposableLambda))
                            throw new AssertionError("incorrect Button call");
                        if (onClick.invoke() != Unit.INSTANCE) throw new AssertionError("incorrect click callback");
                        RowScope scope = () -> "button";
                        content.invoke(scope, composer, changed);
                    }
                }
                """,
        ]
    }
}
#endif

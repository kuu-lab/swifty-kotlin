#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func frameworkRuntimeCapabilitiesRequireClassAndMethodShapes() throws {
        #expect(JVMFrameworkClasspathExposureRules.runtimeProbes.map(\.capability) == [.compose, .metro])
        #expect(WorkManagerPlugin().jvmClasspathRuntimeProbe == nil)
        for (composeAvailable, metroAvailable) in [(true, false), (false, true), (true, true), (false, false)] {
            try withWorkspace { root in
                let composerStart = composeAvailable
                    ? "void startReplaceableGroup(int key);"
                    : "static void startReplaceableGroup(int key) {}"
                let factory = metroAvailable ? "@interface Factory {}" : "class Factory {}"
                let fixtures = [
                    "Composer.java": "package androidx.compose.runtime; public interface Composer { \(composerStart) void endReplaceableGroup(); void implementationDetail(); }",
                    "Composable.java": "package androidx.compose.runtime; public @interface Composable {}",
                    "ReadOnlyComposable.java": "package androidx.compose.runtime; public @interface ReadOnlyComposable {}",
                    "ComposablesKt.java": "package androidx.compose.runtime; public class ComposablesKt { public static Composer getCurrentComposer(Composer composer, int changed) { return composer; } @Composable @ReadOnlyComposable public static int readValue(Composer composer, int changed) { return 1; } }",
                    "MutableIntState.java": "package androidx.compose.runtime; public interface MutableIntState { int getIntValue(); void setIntValue(int value); }",
                    "SnapshotIntStateKt.java": "package androidx.compose.runtime; public class SnapshotIntStateKt { public static MutableIntState mutableIntStateOf(int value) { return null; } }",
                    "CreateGraphKt.java": "package dev.zacsweers.metro; public class CreateGraphKt {}",
                    "DependencyGraph.java": "package dev.zacsweers.metro; public @interface DependencyGraph { \(factory) }",
                    "Function2.java": "package kotlin.jvm.functions; public interface Function2 {}",
                    "ComposableLambda.java": "package androidx.compose.runtime.internal; public interface ComposableLambda {}",
                    "ComposableLambdaKt.java": "package androidx.compose.runtime.internal; public class ComposableLambdaKt { public static ComposableLambda composableLambdaInstance(int key, boolean tracked, Object block) { return null; } }",
                    "ComposeView.java": "package androidx.compose.ui.platform; public class ComposeView { public void setContent(kotlin.jvm.functions.Function2 content) {} public void setContent(int ignored) {} }",
                    "Unrelated.java": "package fixture; public class Unrelated {}",
                ]
                for (name, source) in fixtures {
                    try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
                }
                let compiled = try jvmTool("javac", ["--release", "8", "-d", "classes"] + fixtures.keys.sorted(), root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                let index = try JVMClasspathIndex.load([root.appendingPathComponent("classes").path])
                var expected: Set<JVMClasspathRuntimeCapability> = []
                if composeAvailable { expected.insert(.compose) }
                if metroAvailable { expected.insert(.metro) }
                #expect(index.runtimeCapabilities == expected)
                #expect(index.hasComposeRuntime == composeAvailable)
                #expect(index.classes["androidx/compose/runtime/Composer"] != nil)
                #expect(index.classes["dev/zacsweers/metro/DependencyGraph$Factory"] != nil)
                #expect(index.lazyClassNames.contains("androidx/compose/runtime/Composer") == composeAvailable)
                #expect(index.lazyClassNames.contains("dev/zacsweers/metro/DependencyGraph$Factory") == metroAvailable)
                #expect(!index.lazyClassNames.contains("fixture/Unrelated"))

                let composer = try #require(index.classes["androidx/compose/runtime/Composer"])
                let primitiveState = try #require(index.classes["androidx/compose/runtime/MutableIntState"])
                let unrelated = try #require(index.classes["fixture/Unrelated"])
                // The default-argument adapter is a synthetic classfile entry
                // (javac cannot mark it ACC_SYNTHETIC), so supply the same
                // typed parsed ABI record as the class reader would.
                let genericStateName = "androidx/compose/runtime/MutableState"
                let genericFactoryName = "androidx/compose/runtime/SnapshotStateKt"
                let objectType = JVMValueType.reference("java/lang/Object", nullable: true)
                let genericGet = JVMForeignMethod(owner: genericStateName, name: "getValue", descriptor: "()Ljava/lang/Object;",
                    parameters: [], result: objectType, isStatic: false, isInterface: true, isAbstract: true)
                let genericSet = JVMForeignMethod(owner: genericStateName, name: "setValue", descriptor: "(Ljava/lang/Object;)V",
                    parameters: [objectType], result: .unit, isStatic: false, isInterface: true, isAbstract: true)
                let genericState = JVMClassInfo(name: genericStateName, flags: 0x0601, superclass: nil, interfaces: [],
                    methods: [genericGet, genericSet])
                var genericFactory = JVMClassInfo(name: genericFactoryName, flags: 1, superclass: nil, interfaces: [], methods: [])
                genericFactory.defaultArgumentMethods = [JVMForeignMethod(owner: genericFactoryName, name: "mutableStateOf$default",
                    descriptor: "(Ljava/lang/Object;Landroidx/compose/runtime/SnapshotMutationPolicy;ILjava/lang/Object;)Landroidx/compose/runtime/MutableState;",
                    parameters: [objectType, .reference("androidx/compose/runtime/SnapshotMutationPolicy", nullable: true), .int, objectType],
                    result: .reference(genericStateName, nullable: false), isStatic: true, isInterface: false, isAbstract: false)]
                index.classes[genericStateName] = genericState
                index.classes[genericFactoryName] = genericFactory
                let composerProjection = JVMFrameworkClasspathExposureRules.nominalProjection(composer, in: index)
                let primitiveProjection = JVMFrameworkClasspathExposureRules.nominalProjection(primitiveState, in: index)
                let genericProjection = JVMFrameworkClasspathExposureRules.nominalProjection(genericState, in: index)
                #expect(JVMFrameworkClasspathExposureRules.nominalProjection(unrelated, in: index) == nil)
                if composeAvailable {
                    let opaque = try #require(composerProjection)
                    #expect(opaque.isOpaqueInterface)
                    let rendered = opaque.render(name: "Composer") { $0.name }
                    #expect(rendered == "interface `Composer` {\nstartReplaceableGroup\nendReplaceableGroup\n}\n")
                    #expect(primitiveProjection?.isOpaqueInterface == false)
                    #expect(primitiveProjection?.render(name: "MutableIntState") { $0.name }
                            == "interface `MutableIntState` { var intValue: kotlin.Int }\n")
                    #expect(genericProjection?.isOpaqueInterface == false)
                    #expect(genericProjection?.render(name: "MutableState") { $0.name }
                            == "interface `MutableState`<T> { var value: T }\n")
                    index.classes[genericFactoryName]?.defaultArgumentMethods.removeAll()
                    #expect(JVMFrameworkClasspathExposureRules.nominalProjection(genericState, in: index) == nil)
                } else {
                    #expect(composerProjection == nil)
                    #expect(primitiveProjection == nil)
                    #expect(genericProjection == nil)
                }
                let viewOwner = "androidx/compose/ui/platform/ComposeView"
                let view = try #require(index.classes[viewOwner])
                let content = try #require(view.methods.first { $0.name == "setContent" && $0.descriptor == "(Lkotlin/jvm/functions/Function2;)V" })
                let overload = try #require(view.methods.first { $0.name == "setContent" && $0.descriptor == "(I)V" })
                #expect(JVMFrameworkClasspathExposureRules.supplementalMethodProjection(unrelated, in: index) == nil)
                #expect(JVMFrameworkClasspathExposureRules.supplementalMethodProjection(view, named: "unrelated", in: index) == nil)
                let supplemental = JVMFrameworkClasspathExposureRules.supplementalMethodProjection(view, named: "setContent", in: index)
                if composeAvailable {
                    let projection = try #require(supplemental)
                    #expect(projection.source == "external fun setContent(content: @androidx.compose.runtime.Composable () -> Unit): Unit\n")
                    #expect(projection.replaces(content))
                    #expect(!projection.replaces(overload))
                    let symbol = SymbolID(rawValue: 1)
                    #expect(!projection.bind(name: "unrelated", symbol: symbol, in: index))
                    #expect(index.methods[symbol] == nil)
                    #expect(!index.composeContentSymbols.contains(symbol))
                    #expect(projection.bind(name: "setContent", symbol: symbol, in: index))
                    #expect(index.methods[symbol]?.owner == viewOwner)
                    #expect(index.methods[symbol]?.descriptor == content.descriptor)
                    #expect(index.methods[symbol]?.isStatic == false)
                    #expect(index.composeContentSymbols.contains(symbol))

                    index.classes[viewOwner]?.methods.removeAll { $0.descriptor == content.descriptor }
                    #expect(JVMFrameworkClasspathExposureRules.supplementalMethodProjection(view, in: index) == nil)
                    index.classes[viewOwner] = view
                    index.classes[viewOwner]?.methods = view.methods.map { candidate in
                        var method = candidate
                        if method.descriptor == content.descriptor { method.isProtected = true }
                        return method
                    }
                    #expect(JVMFrameworkClasspathExposureRules.supplementalMethodProjection(view, in: index) == nil)
                    index.classes[viewOwner] = view
                    let lambdaFactory = index.classes[JVMCompose.lambdaFacade]
                    index.classes[JVMCompose.lambdaFacade]?.methods.removeAll()
                    #expect(JVMFrameworkClasspathExposureRules.supplementalMethodProjection(view, in: index) == nil)
                    index.classes[JVMCompose.lambdaFacade] = lambdaFactory
                } else {
                    #expect(supplemental == nil)
                }
                let facade = try #require(index.classes["androidx/compose/runtime/ComposablesKt"])
                let composerGetter = try #require(facade.methods.first { $0.name == "getCurrentComposer" })
                let valueGetter = try #require(facade.methods.first { $0.name == "readValue" })
                let current = JVMKotlinTopLevelProperty(name: "currentComposer", receiver: nil, result: "Composer",
                    getterName: composerGetter.name, getterDescriptor: composerGetter.descriptor)
                let value = JVMKotlinTopLevelProperty(name: "value", receiver: nil, result: "Int",
                    getterName: valueGetter.name, getterDescriptor: valueGetter.descriptor)
                #expect(!JVMFrameworkClasspathExposureRules.exposesTopLevelProperty(current, getter: composerGetter, owner: facade, in: index))
                #expect(valueGetter.composePropertyABI(hasReceiver: false))
                #expect(ComposePlugin.hasJVMComposableAnnotation(valueGetter.annotations))
                #expect(ComposePlugin.hasJVMReadOnlyComposableAnnotation(valueGetter.annotations))
                #expect(!ComposePlugin.hasJVMComposableAnnotation(composerGetter.annotations))
                #expect(!ComposePlugin.hasJVMReadOnlyComposableAnnotation(composerGetter.annotations))
                let annotationCases: [(Bool, Bool, String, String)] = [
                    (false, false, "", ""), (false, true, "", ""),
                    (true, false, "@androidx.compose.runtime.Composable ", " @androidx.compose.runtime.Composable"),
                    (true, true, "@androidx.compose.runtime.Composable @androidx.compose.runtime.ReadOnlyComposable ",
                     " @androidx.compose.runtime.Composable @androidx.compose.runtime.ReadOnlyComposable"),
                ]
                for (composable, readonly, prefix, suffix) in annotationCases {
                    #expect(ComposePlugin.jvmSourceAnnotationPrefix(composable: composable, readOnly: readonly) == prefix)
                    #expect(ComposePlugin.jvmSourceAnnotationSuffix(composable: composable, readOnly: readonly) == suffix)
                }
                #expect(ComposePlugin.jvmComposableDescriptor == "Landroidx/compose/runtime/Composable;")
                #expect(ComposePlugin.jvmReadOnlyComposableDescriptor == "Landroidx/compose/runtime/ReadOnlyComposable;")
                #expect(JVMFrameworkClasspathExposureRules.exposesTopLevelProperty(value, getter: valueGetter, owner: facade, in: index) == composeAvailable)
                #expect(JVMFrameworkClasspathExposureRules.exposesTopLevelProperty(current, getter: composerGetter, owner: unrelated, in: index))

                let sourceManager = SourceManager()
                let projection = JVMPluginSyntheticDeclarationContext(classpath: index, sourceManager: sourceManager)
                if !composeAvailable {
                    _ = sourceManager.addFile(path: "<kswiftk-jvm-import>/compose-intrinsics.kt",
                        contents: Data("package lookalike\nval currentComposer: Int = 0".utf8), origin: .user)
                }
                JVMFrameworkClasspathExposureRules.injectSyntheticDeclarations(projection)
                #expect(index.pluginFile(for: ComposePlugin.currentComposerFileKey) == nil)
                JVMFrameworkClasspathExposureRules.finalizeSyntheticDeclarations(projection)
                if composeAvailable {
                    let file = try #require(index.pluginFile(for: ComposePlugin.currentComposerFileKey))
                    #expect(sourceManager.origin(of: file) == .residualStdlib)
                    #expect(String(decoding: sourceManager.contents(of: file), as: UTF8.self) == """
                        package androidx.compose.runtime
                        val currentComposer: Composer get() = null!!
                        """)
                    let collision = try JVMClasspathIndex.load([root.appendingPathComponent("classes").path])
                    let collidingSources = SourceManager()
                    let contents = sourceManager.contents(of: file)
                    let fake = collidingSources.addFile(path: sourceManager.path(of: file), contents: contents)
                    JVMFrameworkClasspathExposureRules.finalizeSyntheticDeclarations(
                        JVMPluginSyntheticDeclarationContext(classpath: collision, sourceManager: collidingSources)
                    )
                    #expect(collision.hasComposeRuntime)
                    #expect(collision.pluginFile(for: ComposePlugin.currentComposerFileKey) == nil)
                    #expect(collidingSources.origin(of: fake) == .user)
                    #expect(collidingSources.jvmProvenance(of: fake) == nil)
                    #expect(collidingSources.contents(of: fake) == contents)
                    let missingMethod = try JVMClasspathIndex.load([root.appendingPathComponent("classes").path])
                    missingMethod.classes["androidx/compose/runtime/ComposablesKt"]?.methods.removeAll()
                    let absent = SourceManager()
                    JVMFrameworkClasspathExposureRules.finalizeSyntheticDeclarations(
                        JVMPluginSyntheticDeclarationContext(classpath: missingMethod, sourceManager: absent)
                    )
                    #expect(missingMethod.hasComposeRuntime)
                    #expect(missingMethod.pluginFile(for: ComposePlugin.currentComposerFileKey) == nil)
                } else {
                    #expect(index.pluginFile(for: ComposePlugin.currentComposerFileKey) == nil)
                }
            }
        }
    }

    @Test
    func oversizedClasspathFallsBackToReferencedLazyInjection() throws {
        try withWorkspace { root in
            let dependency = try javaFixture(root)

            let eager = try JVMClasspathIndex.load([dependency.path])
            #expect(eager.lazyClassNames.isEmpty)
            #expect(eager.classes["dep/Counter"] != nil)

            let lazy = try JVMClasspathIndex.load(
                [dependency.path], automaticLazyClasspathMemberLimit: 1
            )
            #expect(lazy.classes["dep/Counter"] != nil)
            #expect(lazy.lazyClassNames.contains("dep/Counter"))
            #expect(lazy.lazyClassNames.contains("dep/Child"))
        }
    }

    @Test
    func lazyFileFacadeMembersAreReachableFromImports() throws {
        try withWorkspace { root in
            try """
            package fixture

            class Widget

            suspend fun Widget.render(content: (Int, Int) -> Unit) {
                content(20, 22)
            }
            """.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Provider.kt", "-d", "provider.jar"], root: root)
            let provider = root.appendingPathComponent("provider.jar")
            let index = try JVMClasspathIndex.load(
                [provider.path], automaticLazyClasspathMemberLimit: 1
            )
            #expect(index.lazyClassNames.contains("fixture/ProviderKt"))
            #expect(index.lazyClassNames.contains("fixture/Widget"))

            let consumerPath = root.appendingPathComponent("consumer.kt").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LazyFacadeTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("""
            import fixture.Widget
            import fixture.render

            suspend fun Widget.probe() {
                render { left, right -> println(left + right) }
            }
            """.utf8))
            try index.inject(into: ctx)

            let facadePath = "<kswiftk-jvm-import>/fixture/ProviderKt.kt"
            let facadeID = try #require(ctx.sourceManager.fileID(forPath: facadePath))
            let facade = String(decoding: ctx.sourceManager.contents(of: facadeID), as: UTF8.self)
            // `dottedTypeName` backticks every name segment.
            #expect(facade.contains("suspend fun `fixture`.`Widget`.`render`"))
            #expect(facade.contains("(`kotlin`.`Int`, `kotlin`.`Int`) -> `kotlin`.`Unit`"))
            #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/Widget.kt") != nil)
        }
    }

    @Test
    func suspendFunctionTypeParameterRendersKotlinFunctionType() throws {
        try withWorkspace { root in
            try """
            @file:JvmMultifileClass
            @file:JvmName("ProviderKt")
            package fixture

            class Scope
            """.write(to: root.appendingPathComponent("A.kt"), atomically: true, encoding: .utf8)
            try """
            @file:JvmMultifileClass
            @file:JvmName("ProviderKt")
            package fixture

            interface Marker

            suspend fun <T> run(scope: Scope, block: suspend Scope.() -> T): T = TODO()

            suspend fun <T : Marker> ping(value: T): T = value

            suspend fun <T : Comparable<R>, R> compare(left: () -> T, right: () -> R): Int = 0
            """.write(to: root.appendingPathComponent("B.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["A.kt", "B.kt", "-d", "provider.jar"], root: root)
            let provider = root.appendingPathComponent("provider.jar")
            let index = try JVMClasspathIndex.load([provider.path])

            let consumerPath = root.appendingPathComponent("consumer.kt").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "SuspendFunctionTypeTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("fun main() {}".utf8))
            try index.inject(into: ctx)

            let facadePath = "<kswiftk-jvm-import>/fixture/ProviderKt.kt"
            let facadeID = try #require(ctx.sourceManager.fileID(forPath: facadePath))
            let facade = String(decoding: ctx.sourceManager.contents(of: facadeID), as: UTF8.self)
            #expect(!facade.contains("kotlin.jvm.functions.Function"))
            #expect(facade.contains("<`T`>"))
            #expect(facade.contains("): `T`"))
            #expect(facade.contains("`value`: `T`"))
            #expect(facade.contains("where `T`: fixture.Marker"))
            #expect(facade.contains("kotlin.Comparable<`R`>"))
        }
    }

    @Test
    func lazyMultifileSuspendTypeParameterBoundsJoinClosure() throws {
        try withWorkspace { root in
            try """
            @file:JvmMultifileClass
            @file:JvmName("ProviderKt")
            package fixture

            interface Marker
            """.write(to: root.appendingPathComponent("A.kt"), atomically: true, encoding: .utf8)
            try """
            @file:JvmMultifileClass
            @file:JvmName("ProviderKt")
            package fixture

            suspend fun <T : Marker> ping(value: T): T = value

            fun answer(): Int = 42
            """.write(to: root.appendingPathComponent("B.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["A.kt", "B.kt", "-d", "provider.jar"], root: root)
            let provider = root.appendingPathComponent("provider.jar")
            let index = try JVMClasspathIndex.load(
                [provider.path], automaticLazyClasspathMemberLimit: 1
            )
            #expect(index.lazyClassNames.contains("fixture/ProviderKt"))
            #expect(index.lazyClassNames.contains("fixture/Marker"))

            let consumerPath = root.appendingPathComponent("consumer.kt").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LazySuspendBoundsTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("""
            import fixture.answer

            fun main() { println(answer()) }
            """.utf8))
            try index.inject(into: ctx)

            let facadePath = "<kswiftk-jvm-import>/fixture/ProviderKt.kt"
            let facadeID = try #require(ctx.sourceManager.fileID(forPath: facadePath))
            let facade = String(decoding: ctx.sourceManager.contents(of: facadeID), as: UTF8.self)
            #expect(facade.contains("where `T`: fixture.Marker"))
            #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/Marker.kt") != nil)
        }
    }

    @Test
    func lazyClassInjectionSeesThroughBacktickedImportSegments() throws {
        try withWorkspace { root in
            try """
            package com.example.annotation

            class Widget
            """.write(to: root.appendingPathComponent("Widget.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Widget.kt", "-d", "widget.jar"], root: root)
            let widget = root.appendingPathComponent("widget.jar")
            let index = try JVMClasspathIndex.load(
                [widget.path], automaticLazyClasspathMemberLimit: 1
            )

            let consumerPath = root.appendingPathComponent("consumer.kt").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LazyBacktickImportTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("""
            package consumer

            import com.example.`annotation`.Widget

            fun probe(widget: Widget) {
                println(widget)
            }
            """.utf8))
            try index.inject(into: ctx)

            #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/com/example/annotation/Widget.kt") != nil)
        }
    }

    @Test
    func lazyClassInjectionSkipsBacktickedEscapeOnlySegments() throws {
        try withWorkspace { root in
            try """
            package com.example.annotation

            class Widget
            """.write(to: root.appendingPathComponent("Widget.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Widget.kt", "-d", "widget.jar"], root: root)
            let widget = root.appendingPathComponent("widget.jar")
            let index = try JVMClasspathIndex.load(
                [widget.path], automaticLazyClasspathMemberLimit: 1
            )

            let consumerPath = root.appendingPathComponent("consumer.kt").path
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LazyBacktickEdgeTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            let degenerate = "`" + "." + "`" + "." + "`" + "." + "`"
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("""
            package consumer

            import com.example.`annotation`.Widget

            val marker = "\(degenerate)"

            fun probe(widget: Widget) {
                println(widget)
            }
            """.utf8))
            try index.inject(into: ctx)

            #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/com/example/annotation/Widget.kt") != nil)
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathStubKeepsCoveredKotlinSupertypes() throws {
        try withWorkspace { root in
            let fixturePath = root.appendingPathComponent("Fixture.kt")
            let fixture = """
                package fixture

                import kotlin.coroutines.AbstractCoroutineContextElement
                import kotlin.coroutines.Continuation
                import kotlin.coroutines.ContinuationInterceptor
                import kotlin.coroutines.CoroutineContext

                class ProbeDispatcher private constructor() :
                    AbstractCoroutineContextElement(ContinuationInterceptor.Key),
                    ContinuationInterceptor {
                    companion object {
                        val IO: ProbeDispatcher = ProbeDispatcher()
                    }

                    override fun <T> interceptContinuation(continuation: Continuation<T>): Continuation<T> =
                        continuation
                }
                """
            try fixture.write(to: fixturePath, atomically: true, encoding: .utf8)
            let kotlinc = try jvmTool("kotlinc", ["Fixture.kt", "-d", "fixture.jar"], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")

            let consumer = """
                import fixture.ProbeDispatcher
                import kotlin.coroutines.ContinuationInterceptor
                import kotlin.coroutines.CoroutineContext

                fun probeIOContext(): CoroutineContext = ProbeDispatcher.IO
                fun probeIOElement(): CoroutineContext.Element = ProbeDispatcher.IO
                fun probeIOInterceptor(): ContinuationInterceptor = ProbeDispatcher.IO
                """
            let (_, exit, diagnostics) = try m22Build(
                root: root,
                sources: [("Consumer.kt", consumer)],
                name: "consumer.jar",
                classpath: [root.appendingPathComponent("fixture.jar").path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
        }
    }

    @Test(arguments: [false, true])
    func lazyInheritedSignaturesJoinDependencyClosure(coveredParent: Bool) throws {
        try withWorkspace { root in
            let parent = coveredParent ? "Covered" : "Hidden"
            let visibility = coveredParent ? "public " : ""
            let fixtures = [
                "\(parent).java": "package fixture; \(visibility)class \(parent) { public static Dependency inherited() { return null; } }",
                "Visible.java": "package fixture; public class Visible extends \(parent) {}",
                "Dependency.java": "package fixture; public class Dependency { public Another next() { return null; } }",
                "Another.java": "package fixture; public class Another { public Dependency back() { return null; } }",
                "Unused.java": "package fixture; public class Unused {}",
            ]
            for (name, source) in fixtures {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "classes"] + fixtures.keys.sorted(), root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let sources = SourceManager()
            let ctx = CompilationContext(options: CompilerOptions(
                moduleName: "LazyInheritedSignatures", inputs: ["App.kt"], outputPath: root.appendingPathComponent("out").path,
                emit: .jvmClass, target: .hostDefault(), includeStdlib: false
            ), sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())
            if coveredParent {
                let id = sources.addFile(path: "Covered.kt", contents: Data("package fixture\nopen class Covered".utf8), origin: .residualStdlib)
                ctx.jvmStdlibDeclarationFiles.insert(id)
            }
            _ = sources.addFile(path: "App.kt", contents: Data("import fixture.Visible\nfun probe() = Visible.inherited()".utf8))
            let index = try JVMClasspathIndex.load([root.appendingPathComponent("classes").path], automaticLazyClasspathMemberLimit: 1)
            try index.inject(into: ctx)
            let visible = try #require(sources.fileID(forPath: "<kswiftk-jvm-import>/fixture/Visible.kt"))
            let stub = String(decoding: sources.contents(of: visible), as: UTF8.self)
            #expect(stub.contains("`inherited`(): `fixture`.`Dependency`"))
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/fixture/Dependency.kt") != nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/fixture/Another.kt") != nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/fixture/Unused.kt") == nil)
            #expect(sources.fileID(forPath: "<kswiftk-jvm-import>/fixture/\(parent).kt") == nil)
            let methods = index.classes["fixture/Visible"]?.methods.filter { $0.name == "inherited" }
            #expect(methods?.count == 1)
            #expect(methods?.first?.descriptor == "()Lfixture/Dependency;")
        }
    }

    @Test
    func lazyCoveredSupertypeTypeArgumentsJoinDependencyClosure() throws {
        try withWorkspace { root in
            let fixture = """
                package fixture

                import kotlin.coroutines.CoroutineContext

                class Payload : CoroutineContext.Element {
                    override val key: CoroutineContext.Key<*> get() = PayloadKey
                }

                object PayloadKey : CoroutineContext.Key<Payload>
                """
            try fixture.write(to: root.appendingPathComponent("Fixture.kt"), atomically: true, encoding: .utf8)
            let kotlinc = try jvmTool("kotlinc", ["Fixture.kt", "-d", "fixture.jar"], root: root)
            try #require(kotlinc.exitCode == 0, "\(kotlinc.stderr)")

            let consumerPath = "<kswiftk-jvm>/AuthoredConsumer.kt"
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "LazyCoveredSupertypeTest",
                    inputs: [consumerPath],
                    outputPath: root.appendingPathComponent("out").path,
                    emit: .jvmJar,
                    target: .hostDefault(),
                    includeStdlib: false,
                    allowDefaultStdlibLibrary: false
                ),
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            // Covered Kotlin supertypes come from bundled sources; this
            // stand-in keeps `inject(into:)` off the stdlib resources.
            let coroutineContext = ctx.sourceManager.addFile(
                path: "RenamedBundledCoroutineContext.kt",
                contents: Data("""
                package kotlin.coroutines

                interface CoroutineContext {
                    interface Element
                    interface Key<B : Element>
                }
                """.utf8), origin: .residualStdlib
            )
            ctx.jvmStdlibDeclarationFiles.insert(coroutineContext)
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data("""
            import fixture.PayloadKey

            fun probe() = PayloadKey
            """.utf8))
            let index = try JVMClasspathIndex.load(
                [root.appendingPathComponent("fixture.jar").path],
                automaticLazyClasspathMemberLimit: 1
            )
            try index.inject(into: ctx)

            let keyID = try #require(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/PayloadKey.kt"))
            let keyStub = String(decoding: ctx.sourceManager.contents(of: keyID), as: UTF8.self)
            #expect(keyStub.contains("`fixture`.`Payload`"))
            #expect(ctx.sourceManager.fileID(forPath: "<kswiftk-jvm-import>/fixture/Payload.kt") != nil)
        }
    }
}
#endif

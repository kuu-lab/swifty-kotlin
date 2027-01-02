import struct CompilerJVMABI.JVMImportedComposeCall
import Foundation

extension JVMClasspathIndex {
    var hasComposeRuntime: Bool { runtimeCapabilities.contains(.compose) }

    static let composeView = "androidx/compose/ui/platform/ComposeView"
    static let mutableIntState = "androidx/compose/runtime/MutableIntState"
    static let mutableState = "androidx/compose/runtime/MutableState"
    static let primitiveComposeStates: [(type: String, getter: String, carrier: String)] = [
        ("Double", "DoubleValue", "D"), ("Float", "FloatValue", "F"),
        ("Int", "IntValue", "I"), ("Long", "LongValue", "J"),
    ]

    func composePrimitiveStateSource(owner: String, name: String) -> String? {
        guard let state = Self.primitiveComposeStates.first(where: {
            owner == "androidx/compose/runtime/Mutable" + $0.type + "State"
        }), state.type == "Int" ? composeIntStateFactory != nil : composeStateFactory != nil,
              composeMethod(owner: owner, name: "get" + state.getter,
                          descriptor: "()" + state.carrier, isStatic: false) != nil,
            composeMethod(owner: owner, name: "set" + state.getter,
                          descriptor: "(" + state.carrier + ")V", isStatic: false) != nil
        else { return nil }
        return "interface `\(name)` { var " + state.getter.prefix(1).lowercased() + state.getter.dropFirst()
            + ": kotlin." + state.type + " }\n"
    }

    func composeMethod(owner: String, name: String, descriptor: String, isStatic: Bool) -> JVMForeignMethod? {
        guard hasComposeRuntime, let info = classes[owner] else { return nil }
        let candidates = name.hasSuffix("$default") ? info.defaultArgumentMethods : info.methods
        return candidates.first {
            $0.name == name && $0.descriptor == descriptor && $0.isStatic == isStatic && !$0.isProtected
        }
    }

    var hasComposableLambdaFactory: Bool {
        composeMethod(owner: JVMCompose.lambdaFacade, name: "composableLambdaInstance",
                      descriptor: "(IZLjava/lang/Object;)Landroidx/compose/runtime/internal/ComposableLambda;",
                      isStatic: true) != nil
    }

    var lazyItemsContractMethod: JVMForeignMethod? {
        let lazyPackage = "androidx/compose/foundation/lazy/"
        let descriptor = "(L\(lazyPackage)LazyListScope;ILkotlin/jvm/functions/Function1;Lkotlin/jvm/functions/Function1;Lkotlin/jvm/functions/Function4;ILjava/lang/Object;)V"
        guard hasComposableLambdaFactory, classes[lazyPackage + "LazyItemScope"] != nil else { return nil }
        return composeMethod(owner: lazyPackage + "LazyListScope", name: "items$default", descriptor: descriptor, isStatic: true)
    }

    /// Kotlin-metadata members a hand-written Compose contract stands in
    /// for. Their stubs would drop the `@Composable` lambda annotation and,
    /// as members, win over the contract extension; calls would then fail
    /// with KSWIFTK-SEMA-0493 (`LazyColumn { items(n) { ... } }`).
    func isReplacedByComposeContract(_ method: JVMForeignMethod) -> Bool {
        guard !method.isStatic, method.name == "items",
              method.owner == "androidx/compose/foundation/lazy/LazyListScope",
              method.parameters.first == .int else { return false }
        return lazyItemsContractMethod != nil
    }

    var composeContentMethod: JVMForeignMethod? {
        guard hasComposableLambdaFactory,
              let method = composeMethod(owner: Self.composeView, name: "setContent",
                  descriptor: "(Lkotlin/jvm/functions/Function2;)V", isStatic: false) else { return nil }
        // A Kotlin declaration of an ordinary Function2 is not a Compose
        // callback. Keep the existing physical contract for Java/no metadata.
        if let function = method.kotlinFunction, function.composableParameters != [0] { return nil }
        return method
    }

    var composeIntStateFactory: JVMForeignMethod? {
        guard composeMethod(owner: Self.mutableIntState, name: "getIntValue", descriptor: "()I", isStatic: false) != nil,
              composeMethod(owner: Self.mutableIntState, name: "setIntValue", descriptor: "(I)V", isStatic: false) != nil
        else { return nil }
        return composeMethod(owner: "androidx/compose/runtime/SnapshotIntStateKt", name: "mutableIntStateOf",
                             descriptor: "(I)L\(Self.mutableIntState);", isStatic: true)
    }

    var composeStateFactory: JVMForeignMethod? {
        guard composeMethod(owner: Self.mutableState, name: "getValue", descriptor: "()Ljava/lang/Object;", isStatic: false) != nil,
              composeMethod(owner: Self.mutableState, name: "setValue", descriptor: "(Ljava/lang/Object;)V", isStatic: false) != nil
        else { return nil }
        return composeMethod(owner: "androidx/compose/runtime/SnapshotStateKt", name: "mutableStateOf$default",
                             descriptor: "(Ljava/lang/Object;Landroidx/compose/runtime/SnapshotMutationPolicy;ILjava/lang/Object;)L\(Self.mutableState);", isStatic: true)
    }

    func injectComposeUIContracts(into sourceManager: SourceManager) {
        func inject(_ path: String, _ source: String, method: JVMForeignMethod, composable: JVMImportedComposeCall? = nil) {
            guard let file = sourceManager.addGeneratedJVMDeclaration(
                path: path, contents: Data(source.utf8), provenance: .pluginGenerated
            ) else {
                if let existing = sourceManager.fileID(forPath: path) {
                    pluginBindings.removeProjectedCall(for: existing)
                }
                return
            }
            pluginBindings.registerProjectedCall(method, composable: composable, for: file)
        }

        if let method = composeIntStateFactory {
            inject("<kswiftk-jvm-import>/compose-int-state.kt", """
                package androidx.compose.runtime
                external fun mutableIntStateOf(value: Int): MutableIntState
                """, method: method)
        }
        if let method = composeStateFactory {
            inject("<kswiftk-jvm-import>/compose-state.kt", """
                package androidx.compose.runtime
                external fun <T> mutableStateOf(value: T): MutableState<T>
                """, method: method, composable: .init(defaultMask: 0x2, convention: .kotlinDefault(extensionReceiver: false)))
        }

        // The String overload in Compose Foundation 1.7 has one default mask.
        // Project its text-only form after checking the actual classfile ABI.
        let descriptor = "(Ljava/lang/String;Landroidx/compose/ui/Modifier;Landroidx/compose/ui/text/TextStyle;Lkotlin/jvm/functions/Function1;IZIILandroidx/compose/ui/graphics/ColorProducer;L\(JVMCompose.composer);II)V"
        if let method = composeMethod(owner: "androidx/compose/foundation/text/BasicTextKt", name: "BasicText-VhcvRP8",
                                      descriptor: descriptor, isStatic: true) {
            inject("<kswiftk-jvm-import>/compose-basic-text.kt", """
                package androidx.compose.foundation.text
                @androidx.compose.runtime.Composable external fun BasicText(text: String): Unit
                """, method: method, composable: .init(defaultMask: 0x1FE))
        }

        guard hasComposableLambdaFactory else { return }
        let lazyPackage = "androidx/compose/foundation/lazy/"
        let lazyColumn = "(Landroidx/compose/ui/Modifier;L\(lazyPackage)LazyListState;Landroidx/compose/foundation/layout/PaddingValues;ZLandroidx/compose/foundation/layout/Arrangement$Vertical;Landroidx/compose/ui/Alignment$Horizontal;Landroidx/compose/foundation/gestures/FlingBehavior;ZLkotlin/jvm/functions/Function1;L\(JVMCompose.composer);II)V"
        if classes[lazyPackage + "LazyListScope"] != nil,
           let method = composeMethod(owner: lazyPackage + "LazyDslKt", name: "LazyColumn", descriptor: lazyColumn, isStatic: true) {
            inject("<kswiftk-jvm-import>/compose-lazy-column.kt", """
                package androidx.compose.foundation.lazy
                @androidx.compose.runtime.Composable external fun LazyColumn(content: LazyListScope.() -> Unit): Unit
                """, method: method, composable: .init(defaultMask: 0xFF))
        }
        if let method = lazyItemsContractMethod {
            inject("<kswiftk-jvm-import>/compose-lazy-items.kt", """
                package androidx.compose.foundation.lazy
                external fun LazyListScope.items(count: Int, itemContent: @androidx.compose.runtime.Composable LazyItemScope.(Int) -> Unit): Unit
                """, method: method, composable: .init(defaultMask: 0x6, contentParameter: 1, convention: .kotlinDefault(extensionReceiver: true)))
        }

        // The Material 3 String overload uses three changed masks and one default mask.
        let slots = String(repeating: "Lkotlin/jvm/functions/Function2;", count: 7)
        let textField = "(Ljava/lang/String;Lkotlin/jvm/functions/Function1;Landroidx/compose/ui/Modifier;ZZLandroidx/compose/ui/text/TextStyle;\(slots)ZLandroidx/compose/ui/text/input/VisualTransformation;Landroidx/compose/foundation/text/KeyboardOptions;Landroidx/compose/foundation/text/KeyboardActions;ZIILandroidx/compose/foundation/interaction/MutableInteractionSource;Landroidx/compose/ui/graphics/Shape;Landroidx/compose/material3/TextFieldColors;L\(JVMCompose.composer);IIII)V"
        if let method = composeMethod(owner: "androidx/compose/material3/OutlinedTextFieldKt", name: "OutlinedTextField", descriptor: textField, isStatic: true) {
            inject("<kswiftk-jvm-import>/compose-outlined-text-field.kt", """
                package androidx.compose.material3
                @androidx.compose.runtime.Composable external fun OutlinedTextField(value: String, onValueChange: (String) -> Unit, label: @androidx.compose.runtime.Composable () -> Unit, singleLine: Boolean): Unit
                """, method: method, composable: .init(defaultMask: 0x7DFFBC, contentParameter: 2, convention: .composable(changedMasks: 3)))
        }
        // Compose 1.7 Column has three defaulted parameters before its required content.
        let columnDescriptor = "(Landroidx/compose/ui/Modifier;Landroidx/compose/foundation/layout/Arrangement$Vertical;Landroidx/compose/ui/Alignment$Horizontal;Lkotlin/jvm/functions/Function3;L\(JVMCompose.composer);II)V"
        if classes["androidx/compose/foundation/layout/ColumnScope"] != nil,
           let method = composeMethod(owner: "androidx/compose/foundation/layout/ColumnKt", name: "Column",
                                      descriptor: columnDescriptor, isStatic: true),
           method.kotlinComposeABI == nil {
            inject("<kswiftk-jvm-import>/compose-column.kt", """
                package androidx.compose.foundation.layout
                @androidx.compose.runtime.Composable external fun Column(content: @androidx.compose.runtime.Composable ColumnScope.() -> Unit): Unit
                """, method: method, composable: .init(defaultMask: 0x7, contentParameter: 0))
        }

        // Material 3 1.3 Button keeps its click callback and content explicit.
        let buttonDescriptor = "(Lkotlin/jvm/functions/Function0;Landroidx/compose/ui/Modifier;ZLandroidx/compose/ui/graphics/Shape;Landroidx/compose/material3/ButtonColors;Landroidx/compose/material3/ButtonElevation;Landroidx/compose/foundation/BorderStroke;Landroidx/compose/foundation/layout/PaddingValues;Landroidx/compose/foundation/interaction/MutableInteractionSource;Lkotlin/jvm/functions/Function3;L\(JVMCompose.composer);II)V"
        if classes["androidx/compose/foundation/layout/RowScope"] != nil,
           let method = composeMethod(owner: "androidx/compose/material3/ButtonKt", name: "Button",
                                      descriptor: buttonDescriptor, isStatic: true) {
            inject("<kswiftk-jvm-import>/compose-button.kt", """
                package androidx.compose.material3
                @androidx.compose.runtime.Composable external fun Button(onClick: () -> Unit, content: @androidx.compose.runtime.Composable androidx.compose.foundation.layout.RowScope.() -> Unit): Unit
                """, method: method, composable: .init(defaultMask: 0x1FE, contentParameter: 1))
        }
    }
}

extension JVMKotlinType {
    // The metadata writer needs the same annotation identity as the reader,
    // without exposing the plugin implementation across modules.
    package static var composableMetadataAnnotationName: String {
        ComposePlugin.jvmComposableBinaryName
    }
}

extension ComposePlugin {
    static let jvmComposableBinaryName = composableFQName.replacingOccurrences(of: ".", with: "/")
    static let jvmComposableDescriptor = "L" + jvmComposableBinaryName + ";"
    static let jvmReadOnlyComposableDescriptor = "L" + readonlyComposableFQName.replacingOccurrences(of: ".", with: "/") + ";"

    // Kotlin source text has an exact annotation order and whitespace contract.
    // Precompute all rendered variants once, including both placement forms;
    // classfile method/property rendering performs no per-call string assembly.
    private static let jvmComposableSource = "@" + composableFQName
    private static let jvmReadOnlyComposableSource = jvmComposableSource + " @" + readonlyComposableFQName
    private static let jvmComposablePrefix = jvmComposableSource + " "
    private static let jvmReadonlyPrefix = jvmReadOnlyComposableSource + " "
    private static let jvmComposableSuffix = " " + jvmComposableSource
    private static let jvmReadonlySuffix = " " + jvmReadOnlyComposableSource

    static func hasJVMComposableAnnotation(_ annotations: [JVMAnnotation]) -> Bool {
        annotations.contains { $0.descriptor == jvmComposableDescriptor }
    }

    static func hasJVMReadOnlyComposableAnnotation(_ annotations: [JVMAnnotation]) -> Bool {
        annotations.contains { $0.descriptor == jvmReadOnlyComposableDescriptor }
    }

    static func jvmSourceAnnotationPrefix(composable: Bool, readOnly: Bool = false) -> String {
        composable ? (readOnly ? jvmReadonlyPrefix : jvmComposablePrefix) : ""
    }

    static func jvmSourceAnnotationSuffix(composable: Bool, readOnly: Bool = false) -> String {
        composable ? (readOnly ? jvmReadonlySuffix : jvmComposableSuffix) : ""
    }

    static let currentComposerFileKey = JVMPluginFileStateKey(pluginID: ComposePlugin().id, declaration: "currentComposer")
    var jvmClasspathRuntimeProbe: JVMClasspathRuntimeProbe? { Self.runtimeProbe }

    static let runtimeProbe = JVMClasspathRuntimeProbe(
        capability: .compose,
        classifiers: [
            .init(name: JVMCompose.composer, kind: .interface, instanceMethods: [
                .init(name: JVMCompose.begin, descriptor: "(I)V"),
                .init(name: JVMCompose.end, descriptor: "()V"),
            ]),
            .init(name: ComposePlugin.jvmComposableBinaryName, kind: .annotation),
        ],
        lazyPackagePrefix: "androidx/compose/"
    )

    func jvmClasspathFunctionSourceProjection(_ method: JVMForeignMethod, role: JVMClasspathSourceRole) -> JVMClasspathFunctionSourceProjection? {
        guard let abi = method.kotlinComposeABI else { return nil }
        return .init(annotationPrefix: Self.jvmSourceAnnotationPrefix(composable: true,
            readOnly: role == .nominalMember && Self.hasJVMReadOnlyComposableAnnotation(method.annotations)),
            hasDefaultArguments: abi.defaults > 0)
    }

    func jvmClasspathPropertySourceAnnotation(_ getter: JVMForeignMethod, role: JVMClasspathSourceRole) -> String? {
        switch role {
        case .fileFacade:
            guard Self.hasJVMComposableAnnotation(getter.annotations) else { return nil }
            return Self.jvmSourceAnnotationPrefix(composable: true,
                readOnly: Self.hasJVMReadOnlyComposableAnnotation(getter.annotations))
        case .nominalMember:
            guard getter.composePropertyABI(hasReceiver: false) else { return nil }
            return Self.jvmSourceAnnotationSuffix(composable: true,
                readOnly: Self.hasJVMReadOnlyComposableAnnotation(getter.annotations))
        }
    }

    func jvmClasspathNominalProjection(_ info: JVMClassInfo, in classpath: JVMClasspathIndex) -> JVMClasspathNominalProjection? {
        if classpath.hasComposeRuntime && info.name == JVMCompose.composer {
            // The lowering calls these group operations directly. Composer's
            // implementation types are not part of the source closure.
            return .opaqueInterface(info.methods.filter { [JVMCompose.begin, JVMCompose.end].contains($0.name) })
        }
        guard classpath.hasComposeRuntime, info.name.hasPrefix("androidx/compose/runtime/Mutable"),
              let name = info.name.split(separator: "/").last.map(String.init) else { return nil }
        if let primitiveState = classpath.composePrimitiveStateSource(owner: info.name, name: name) {
            return .source(primitiveState)
        }
        if info.name == JVMClasspathIndex.mutableState, classpath.composeStateFactory != nil {
            return .source("interface `\(name)`<T> { var value: T }\n")
        }
        return nil
    }

    func jvmClasspathSupplementalMethodProjection(_ info: JVMClassInfo, named name: String?, in classpath: JVMClasspathIndex) -> JVMClasspathSupplementalMethodProjection? {
        guard (name == nil || name == "setContent"), info.name == JVMClasspathIndex.composeView,
              let method = classpath.composeContentMethod else { return nil }
        return JVMClasspathSupplementalMethodProjection(
            sourceName: "setContent",
            source: "external fun setContent(content: @androidx.compose.runtime.Composable () -> Unit): Unit\n",
            method: method,
            recordBinding: { $0.pluginBindings.recordContentBinding(for: $1) }
        )
    }

    func exposesJVMClasspathTopLevelProperty(_ property: JVMKotlinTopLevelProperty, getter: JVMForeignMethod,
                                            owner: JVMClassInfo, in classpath: JVMClasspathIndex) -> Bool {
        // The separately injected currentComposer contract owns this source
        // declaration; suppress metadata versions regardless of runtime availability.
        if owner.name == "androidx/compose/runtime/ComposablesKt", property.name == "currentComposer" { return false }
        return !getter.composePropertyABI(hasReceiver: property.receiver != nil) || classpath.hasComposeRuntime
    }

    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        context.classpath.injectComposeUIContracts(into: context.sourceManager)
    }

    func finalizeSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        let classpath = context.classpath
        if classpath.hasComposeRuntime,
           classpath.classes["androidx/compose/runtime/ComposablesKt"]?.methods.contains(where: {
               $0.name == "getCurrentComposer" && $0.isStatic
                   && $0.descriptor == "(L\(JVMCompose.composer);I)L\(JVMCompose.composer);"
           }) == true {
            let source = """
                package androidx.compose.runtime
                val currentComposer: Composer get() = null!!
                """
            context.register(source, path: "<kswiftk-jvm-import>/compose-intrinsics.kt",
                             key: Self.currentComposerFileKey)
        }
    }
}

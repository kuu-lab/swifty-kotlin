import Foundation

enum JVMMetro: String {
    case createGraph
    case createGraphFactory

    static let package = "dev/zacsweers/metro/"
    static let sourcePackage = "dev.zacsweers.metro"
    static let annotationPrefix = "L" + package
    static let facade = package + "CreateGraphKt"
    static let graph = "L" + package + "DependencyGraph;"
    static let factory = "L" + package + "DependencyGraph$Factory;"
    static let provides = "L" + package + "Provides;"
    static let inject = "L" + package + "Inject;"
    static let singleIn = "L" + package + "SingleIn;"
    static let qualifier = "L" + package + "Qualifier;"
    static let contributesTo = "L" + package + "ContributesTo;"
    static let contributesBinding = "L" + package + "ContributesBinding;"
    static let contributesIntoSet = "L" + package + "ContributesIntoSet;"
    static let binds = "L" + package + "Binds;"
    static let intoSet = "L" + package + "IntoSet;"
    static let graphExtension = "L" + package + "GraphExtension;"
    static let extensionFactory = "L" + package + "GraphExtension$Factory;"
    static let contribution = "L" + package + "internal/MetroContribution;"
    static let origin = "L" + package + "Origin;"
    static let implementation = "L" + package + "internal/MetroImplMarker;"
    static let provider = "L" + package + "internal/CallableMetadata;"
    static let invoke = "L" + package + "internal/GraphFactoryInvokeFunctionMarker;"
    static let annotationDescriptors: Set<String> = [
        graph, factory, implementation, provider, invoke, provides, inject, singleIn, qualifier,
        contributesTo, contributesBinding, contributesIntoSet, binds, intoSet, graphExtension, extensionFactory,
        contribution, "L" + package + "BindingContainer;", origin,
    ]

    static let sourcePath = "<kswiftk-jvm-import>/metro-intrinsics.kt"
    static let source = """
    package dev.zacsweers.metro

    inline fun <reified T : Any> createGraph(): T = null!!
    inline fun <reified T : Any> createGraphFactory(): T = null!!
    """

    static func hidesFromSource(_ info: JVMClassInfo) -> Bool {
        info.annotations.contains { $0.descriptor == implementation || $0.descriptor == provider }
    }
}

extension JVMFunctionBuilder {
    func importedMetroCall(_ binding: CallBinding, id: ExprID) throws -> JVMIntrinsicResult? {
        guard let imports = context.jvmImports,
              let declarations = imports.pluginFile(for: MetroPlugin.syntheticFileKey),
              let symbol = program.sema.symbols.symbol(binding.chosenCallee),
              symbol.declSite?.start.file == declarations,
              let entry = JVMMetro(rawValue: context.interner.resolve(symbol.name))
        else { return nil }

        let missingArtifact = "Metro \(entry.rawValue) requires a concrete type and its Metro-generated JVM artifact on the classpath."
        guard let type = binding.substitutedTypeArguments.first.map({ program.specialized($0) }),
              case let .classType(nominal) = program.sema.types.kind(of: type) else {
            throw fail(missingArtifact, id)
        }
        let name = try program.className(nominal.classSymbol)
        let resultType = try program.expressionType(id)
        switch entry {
        case .createGraphFactory:
            guard let field = program.metroFactoryFields[nominal.classSymbol] ?? imports.metroFactoryInstance(name) else {
                throw fail(missingArtifact, id)
            }
            let instance = try loadStatic(field)
            return JVMIntrinsicResult(value: try convert(instance, to: resultType))
        case .createGraph:
            guard let (field, method) = imports.metroGraphInvoker(name) else { throw fail(missingArtifact, id) }
            let companion = try loadStatic(field)
            return JVMIntrinsicResult(value: try jdkCall(
                method.owner, method.name, [], method.result, receiver: companion, resolved: resultType
            ))
        }
    }
}

struct MetroPlugin: CompilerPlugin {
    static let syntheticFileKey = JVMPluginFileStateKey(pluginID: "dev.zacsweers.metro", declaration: "graph-intrinsics")
    var id: String { Self.syntheticFileKey.pluginID }

    var jvmClasspathRuntimeProbe: JVMClasspathRuntimeProbe? { Self.runtimeProbe }

    static let runtimeProbe = JVMClasspathRuntimeProbe(
        capability: .metro,
        classifiers: [
            .init(name: JVMMetro.facade, kind: .present),
            .init(name: JVMMetro.package + "DependencyGraph", kind: .annotation),
            .init(name: JVMMetro.package + "DependencyGraph$Factory", kind: .annotation),
        ],
        lazyPackagePrefix: JVMMetro.package
    )

    func excludesJVMClasspathClass(_ info: JVMClassInfo) -> Bool {
        JVMMetro.hidesFromSource(info)
    }

    func excludesJVMClasspathMethod(_ method: JVMForeignMethod, hasKotlinMetadata: Bool) -> Bool {
        if method.isSynthetic, method.isStatic, method.owner == JVMMetro.facade,
           JVMMetro(rawValue: method.name) != nil { return true }
        // Exclude generated static forwarders. The companion's instance method
        // can still implement a user-declared factory interface.
        return method.isStatic && method.annotations.contains { $0.descriptor == JVMMetro.invoke }
    }

    func injectSyntheticJVMDeclarations(_ context: JVMPluginSyntheticDeclarationContext) {
        guard context.classpath.runtimeCapabilities.contains(.metro) else { return }
        context.register(JVMMetro.source, path: JVMMetro.sourcePath, key: Self.syntheticFileKey)
    }

    func lowerJVMCall(_ context: JVMPluginCallLoweringContext) throws -> JVMIntrinsicResult? {
        try context.builder.importedMetroCall(context.binding, id: context.expression)
    }
}

extension JVMClasspathIndex {
    func metroClassInfo(_ name: String) -> JVMClassInfo? { hierarchyClassInfo(name) }

    var metroAnnotatedClasses: [JVMClassInfo] {
        hierarchyClassInfos {
            $0.annotations.contains { JVMMetro.annotationDescriptors.contains($0.descriptor) }
        }.sorted { $0.name < $1.name }
    }

    func metroFactoryInstance(_ factory: String) -> JVMField? {
        guard let factoryInfo = hierarchyClassInfo(factory),
              factoryInfo.annotations.contains(where: { $0.descriptor == JVMMetro.factory }) else { return nil }
        let name = factory + "$Impl"
        if let impl = hierarchyClassInfo(name), impl.flags & 1 != 0, impl.interfaces.contains(factory),
           impl.annotations.contains(where: { $0.descriptor == JVMMetro.implementation }),
           let instance = metroSingleton(in: impl, named: "INSTANCE", type: name) {
            return instance
        }
        return metroCompanionFactory(for: factoryInfo)
    }

    private func metroCompanionFactory(for factory: JVMClassInfo) -> JVMField? {
        guard let graphName = hierarchyOuterName(factory.name),
              let graph = hierarchyClassInfo(graphName),
              graph.annotations.contains(where: { $0.descriptor == JVMMetro.graph }),
              let companion = hierarchyClassInfo(graphName + "$Companion"),
              companion.flags & 1 != 0, companion.interfaces.contains(factory.name),
              companion.methods.contains(where: { method in
                  !method.isStatic && !method.isProtected
                      && method.annotations.contains(where: { $0.descriptor == JVMMetro.invoke })
                      && factory.methods.contains(where: {
                          $0.isAbstract && $0.name == method.name && $0.descriptor == method.descriptor
                      })
              }) else { return nil }
        return metroSingleton(in: graph, named: "Companion", type: companion.name)
    }

    func metroGraphInvoker(_ graph: String) -> (JVMField, JVMForeignMethod)? {
        let companion = graph + "$Companion"
        guard let info = hierarchyClassInfo(graph),
              info.annotations.contains(where: { $0.descriptor == JVMMetro.graph }),
              let field = metroSingleton(in: info, named: "Companion", type: companion),
              let owner = hierarchyClassInfo(companion), owner.flags & 1 != 0,
              let method = owner.methods.first(where: {
                  $0.name == "invoke" && $0.descriptor == "()L" + graph + ";" && !$0.isStatic && !$0.isProtected
                      && $0.annotations.contains(where: { $0.descriptor == JVMMetro.invoke })
              }) else { return nil }
        return (field, method)
    }

    private func metroSingleton(in owner: JVMClassInfo, named name: String, type: String) -> JVMField? {
        guard let field = owner.fields.first(where: {
            $0.name == name && $0.descriptor == "L" + type + ";" && $0.isPublic && $0.isStatic
        }) else { return nil }
        return JVMField(owner: owner.name, name: name, type: .reference(type, nullable: false), access: field.access)
    }
}

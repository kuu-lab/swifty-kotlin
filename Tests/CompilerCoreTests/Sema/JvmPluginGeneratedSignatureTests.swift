@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JvmPluginGeneratedSignatureTests {
    @Test
    func planLookupsKeepSymbolKindsAndIgnoreUnresolvedNames() throws {
        let ctx = try semaContext(
            from: [
                "package kotlinx.serialization\ninterface KSerializer<T>",
                """
                package fixture
                class Target(val value: Int)
                fun interface Action { fun invoke(value: Int) }
                interface Ordinary
                """,
            ],
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("fixture.Target"))
        let property = try #require(ctx.symbol("fixture.Target.value"))
        let action = try #require(ctx.symbol("fixture.Action"))
        let names = ["int", "string", "boolean", "unit", "fallback"]
        let plugin = JvmCompilerPlugin(
            jarPath: "fixture.jar",
            descriptor: JvmPluginInspectionResult(pluginId: "fixture", commandLineProcessor: "", registrar: "", options: [])
        ) { _, _, _ in
            let types = ["kotlin.Int", "kotlin.String", "kotlin.Boolean", "kotlin.Unit", "unknown"]
            let methods = zip(names, types).map {
                JvmSyntheticMethodPlan(classFqName: "fixture.Target", name: $0, returnType: $1)
            }
            return JvmSemaTransformPlan(
                syntheticConstructors: [.init(classFqName: "missing.Type", runsInitializers: false)],
                syntheticMethods: methods + [.init(classFqName: "missing.Type", name: "lost", returnType: "kotlin.Unit")],
                serializableClasses: ["missing.Type", "fixture.Action", "fixture.Target"],
                samWithReceiverInterfaces: ["missing.Type", "fixture.Ordinary", "fixture.Action"],
                assignmentOverloadTargets: ["missing.Type", "fixture.Target", "fixture.Target.value", "fixture.Action.invoke"]
            )
        }
        let context = CompilerPluginSemaContext(
            ast: try #require(ctx.ast), symbols: sema.symbols, types: sema.types, bindings: sema.bindings,
            diagnostics: ctx.diagnostics, interner: ctx.interner,
            pluginConfig: CompilerPluginConfig.parse(frontendFlags: []), sema: sema
        )
        plugin.applySemaTransform(context)
        plugin.applyPostInheritanceSemaTransform(context)
        let types = sema.types
        let returns = [types.intType, types.stringType, types.booleanType, types.unitType, types.unitType]
        #expect(plugin.planBox.syntheticMethodSymbols.count == names.count)
        for (name, expected) in zip(names, returns) {
            let method = try #require(ctx.symbol("fixture.Target." + name))
            #expect(sema.symbols.functionSignature(for: method)?.returnType == expected)
        }
        #expect(sema.pluginGeneratedConstructors.isEmpty)
        #expect(Set(sema.serializationClasses.keys) == [owner])
        #expect(sema.samWithReceiverInterfaces == [action])
        #expect(sema.assignmentOverloadTypes == [owner])
        #expect(sema.assignmentOverloadProperties == [property])
    }

    @Test
    func generatedMethodsKeepOnlyTheirOwnersOwnTypeParameters() throws {
        let ctx = try semaContext(
            from: "package fixture\nclass Outer<A> { inner class Child<B>(val value: B) }",
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let ownerName = "fixture.Outer.Child"
        let owner = try #require(ctx.symbol(ownerName))
        let own = sema.types.nominalTypeParameterSymbols(for: owner)
        let outer = sema.types.enclosingTypeParameterSymbols(for: owner)
        try #require(own.count == 1 && outer.count == 1)
        let plugin = JvmCompilerPlugin(
            jarPath: "fixture.jar",
            descriptor: JvmPluginInspectionResult(pluginId: "fixture", commandLineProcessor: "", registrar: "", options: [])
        ) { _, _, _ in
            JvmSemaTransformPlan(
                syntheticConstructors: [.init(classFqName: ownerName, runsInitializers: false)],
                syntheticMethods: [.init(classFqName: ownerName, name: "generated", returnType: "kotlin.Int")]
            )
        }
        let context = CompilerPluginSemaContext(
            ast: try #require(ctx.ast), symbols: symbols, types: sema.types, bindings: sema.bindings,
            diagnostics: ctx.diagnostics, interner: ctx.interner,
            pluginConfig: CompilerPluginConfig.parse(frontendFlags: []), sema: sema
        )
        plugin.applySemaTransform(context)
        plugin.applyPostInheritanceSemaTransform(context)
        let method = try #require(plugin.planBox.syntheticMethodSymbols.keys.first)
        let ctor = try #require(sema.pluginGeneratedConstructors.keys.first)
        let methodSignature = try #require(symbols.functionSignature(for: method))
        let ctorSignature = try #require(symbols.functionSignature(for: ctor))
        #expect(methodSignature.typeParameterSymbols == own)
        #expect(ctorSignature.typeParameterSymbols == outer + own)
        #expect(methodSignature.classTypeParameterCount == 1)
        #expect(ctorSignature.classTypeParameterCount == 2)
        #expect(methodSignature.receiverType == ctorSignature.returnType)
        for id in [method, ctor] {
            let declaration = try #require(symbols.symbol(id))
            #expect(symbols.parentSymbol(for: id) == owner)
            #expect(declaration.visibility == .public && declaration.flags.contains(.synthetic))
        }
    }
}

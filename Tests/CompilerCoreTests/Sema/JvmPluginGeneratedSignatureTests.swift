@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct JvmPluginGeneratedSignatureTests {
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

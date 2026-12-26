@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledLinkedExtensionSignatureTests {
    @Test
    func coarseShapeDoesNotClaimDifferentConcreteReceiverOrLink() throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        let source = """
            package example
            public class Ref<T>
            public class First
            public class Second
            @kotlin.internal.KsSymbolName("same_link")
            public external fun example.Ref<example.First>.decode(): kotlin.String
            @kotlin.internal.KsSymbolName("second_link")
            public external fun example.Ref<example.Second>.decode(): kotlin.String
            @kotlin.internal.KsSymbolName("projected")
            public external fun example.Ref<*>.projected(): kotlin.String
            @kotlin.internal.KsSymbolName("unqualified")
            public external fun Ref<First>.unqualified(): kotlin.String
            @kotlin.internal.KsSymbolName("wrong_arity")
            public external fun example.Ref<example.First>.arity(value: Int): kotlin.String
            @kotlin.internal.KsSymbolName("set_link")
            public external operator fun example.Ref<example.First>.set(index: kotlin.Int, value: kotlin.String): kotlin.Unit
            @kotlin.internal.KsSymbolName("default_link")
            public external fun example.Ref<example.First>.defaulted(value: kotlin.Int = 0): kotlin.String
            @kotlin.internal.KsSymbolName("vararg_link")
            public external fun example.Ref<example.First>.spread(vararg value: kotlin.Int): kotlin.String
            """
        _ = ctx.sourceManager.addFile(path: "__bundled_linked_owner.kt", contents: Data(source.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "user-link.kt", contents: Data("""
            package example
            @kotlin.internal.KsSymbolName("user_link")
            public external fun example.Ref<example.First>.userDecode(): kotlin.String
            """.utf8), origin: .user)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let i = ctx.interner
        let pkg = ["example"].map(i.intern)
        let owner = ["example", "Ref"].map(i.intern)
        let string = BundledLinkedNominalType(["kotlin", "String"].map(i.intern))
        let int = BundledLinkedNominalType(["kotlin", "Int"].map(i.intern))
        func receiver(_ name: String, nullable: Bool = false) -> BundledLinkedNominalType {
            BundledLinkedNominalType(owner, arguments: [
                BundledLinkedNominalType(["example", name].map(i.intern))
            ], nullable: nullable)
        }
        func signature(_ name: String, _ receiver: BundledLinkedNominalType, _ link: String,
                       result: BundledLinkedNominalType? = nil) -> BundledLinkedConcreteExtensionSignature {
            BundledLinkedConcreteExtensionSignature(
                packageFQName: pkg, name: i.intern(name), receiver: receiver,
                result: result ?? string, link: link
            )
        }
        var index = BundledDeclarationIndex.build(
            ast: ast, symbols: SymbolTable(), types: TypeSystem(),
            sourceManager: ctx.sourceManager, interner: i, includeUserSources: true
        )
        #expect(index.contains(owner: owner, name: i.intern("decode"), arity: 0))
        #expect(index.containsSourceLinkedConcreteExtension(signature("decode", receiver("First"), "same_link")))
        #expect(index.containsSourceLinkedConcreteExtension(signature("decode", receiver("Second"), "second_link")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("decode", receiver("Second"), "same_link")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("decode", receiver("First"), "second_link")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("decode", receiver("First", nullable: true), "same_link")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("decode", receiver("First"), "same_link", result: int)))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("projected", receiver("First"), "projected")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("unqualified", receiver("First"), "unqualified")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("arity", receiver("First"), "wrong_arity")))
        #expect(!index.containsSourceLinkedConcreteExtension(signature("userDecode", receiver("First"), "user_link")))
        let unit = BundledLinkedNominalType(["kotlin", "Unit"].map(i.intern))
        let exactIndex = BundledLinkedExtensionParameter(name: i.intern("index"), type: int)
        let exactValue = BundledLinkedExtensionParameter(name: i.intern("value"), type: string)
        func setter(_ parameters: [BundledLinkedExtensionParameter], operatorFlag: Bool = true) -> BundledLinkedConcreteExtensionSignature {
            BundledLinkedConcreteExtensionSignature(
                packageFQName: pkg, name: i.intern("set"), receiver: receiver("First"),
                parameters: parameters, isOperator: operatorFlag, result: unit, link: "set_link"
            )
        }
        #expect(index.containsSourceLinkedConcreteExtension(setter([exactIndex, exactValue])))
        #expect(!index.containsSourceLinkedConcreteExtension(setter([exactIndex, exactValue], operatorFlag: false)))
        #expect(!index.containsSourceLinkedConcreteExtension(setter([exactValue, exactIndex])))
        #expect(!index.containsSourceLinkedConcreteExtension(setter([
            BundledLinkedExtensionParameter(name: i.intern("position"), type: int), exactValue,
        ])))
        #expect(!index.containsSourceLinkedConcreteExtension(setter([
            exactIndex, BundledLinkedExtensionParameter(name: i.intern("value"), type: int),
        ])))
        for (name, link) in [("defaulted", "default_link"), ("spread", "vararg_link")] {
            #expect(!index.containsSourceLinkedConcreteExtension(BundledLinkedConcreteExtensionSignature(
                packageFQName: pkg, name: i.intern(name), receiver: receiver("First"),
                parameters: [BundledLinkedExtensionParameter(name: i.intern("value"), type: int)],
                result: string, link: link
            )))
        }
        index.insert(BundledMemberKey(ownerFQName: owner, name: i.intern("other"), arity: 0))
        index.insertImportedStdlibSymbols(keys: [], interner: i)
        #expect(index.containsSourceLinkedConcreteExtension(signature("decode", receiver("Second"), "second_link")))
    }

    @Test(arguments: [false, true])
    func deferredFallbackRechecksMaterializedImportedOwnership(sameReceiver: Bool) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let pkg = ["example"].map(interner.intern)
        let name = interner.intern("decode")
        let fqName = pkg + [name]
        let imported = symbols.define(
            kind: .function, name: name, fqName: fqName, declSite: nil,
            visibility: .public, flags: [.importedLibrary]
        )
        let expectedReceiver = types.intType
        let importedReceiver = sameReceiver ? expectedReceiver : types.longType
        let key = BundledLinkedConcreteExtensionSignature(
            packageFQName: pkg, name: name,
            receiver: BundledLinkedNominalType(["kotlin", "Int"].map(interner.intern)),
            result: BundledLinkedNominalType(["kotlin", "String"].map(interner.intern)),
            link: "example_decode"
        )
        var loaded = false
        symbols.setLazyImportedMetadataLoader(lazyShells: [imported]) { id in
            guard id == imported else { return }
            loaded = true
            symbols.markImportedStdlibSymbol(id)
            symbols.setExternalLinkName("example_decode", for: id)
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: importedReceiver, parameterTypes: [], returnType: types.stringType),
                for: id
            )
            symbols.drainPendingShellWorkAfterMaterialization(for: id)
        }
        defer { symbols.setLazyImportedMetadataLoader(nil) }
        DataFlowSemaPhase().registerLinkedConcreteExtensionFallback(
            key, receiverType: expectedReceiver, resultType: types.stringType,
            bundledIndex: .empty, symbols: symbols, interner: interner
        )
        #expect(!loaded)
        #expect(symbols.lookupAll(fqName: fqName) == [imported])
        _ = symbols.functionSignature(for: imported)
        #expect(loaded)
        #expect(!symbols.isSyntheticStubSymbol(imported))
        #expect(symbols.symbol(imported)?.flags.contains(.synthetic) == false)
        let candidates = symbols.lookupAll(fqName: fqName)
        #expect(candidates.count == (sameReceiver ? 1 : 2))
        let matched = try #require(candidates.first {
            symbols.functionSignature(for: $0)?.receiverType == expectedReceiver
        })
        #expect(symbols.isSyntheticStubSymbol(matched) == !sameReceiver)
        #expect(symbols.externalLinkName(for: matched) == "example_decode")
    }
}

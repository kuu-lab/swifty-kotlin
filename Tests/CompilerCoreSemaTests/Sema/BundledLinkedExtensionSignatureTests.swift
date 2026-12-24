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
                       result: BundledLinkedNominalType? = nil) -> BundledLinkedZeroArgExtensionSignature {
            BundledLinkedZeroArgExtensionSignature(
                packageFQName: pkg, name: i.intern(name), receiver: receiver,
                result: result ?? string, link: link
            )
        }
        var index = BundledDeclarationIndex.build(
            ast: ast, symbols: SymbolTable(), types: TypeSystem(),
            sourceManager: ctx.sourceManager, interner: i, includeUserSources: true
        )
        #expect(index.contains(owner: owner, name: i.intern("decode"), arity: 0))
        #expect(index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("First"), "same_link")))
        #expect(index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("Second"), "second_link")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("Second"), "same_link")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("First"), "second_link")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("First", nullable: true), "same_link")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("First"), "same_link", result: int)))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("projected", receiver("First"), "projected")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("unqualified", receiver("First"), "unqualified")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("arity", receiver("First"), "wrong_arity")))
        #expect(!index.containsSourceLinkedZeroArgExtension(signature("userDecode", receiver("First"), "user_link")))
        index.insert(BundledMemberKey(ownerFQName: owner, name: i.intern("other"), arity: 0))
        index.insertImportedStdlibSymbols(keys: [], interner: i)
        #expect(index.containsSourceLinkedZeroArgExtension(signature("decode", receiver("Second"), "second_link")))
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
        let key = BundledLinkedZeroArgExtensionSignature(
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
        DataFlowSemaPhase().registerLinkedZeroArgExtensionFallback(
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

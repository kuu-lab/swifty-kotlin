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
}

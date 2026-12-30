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
        index.insertImportedStdlibSymbols(keys: [])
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

@Suite
struct BundledLinkedMemberSignatureTests {
    @Test
    func exactSourceOwnerDistinguishesSameArityAndSharedLink() throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        let source = """
            package example
            public abstract class Stream {
                @kotlin.internal.KsSymbolName("write_shared")
                public open external fun write(buffer: kotlin.ByteArray): kotlin.Unit
                @kotlin.internal.KsSymbolName("write_shared")
                public open external fun write(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Unit
                @kotlin.internal.KsSymbolName("close")
                public open external override fun close(): kotlin.Unit
                @kotlin.internal.KsSymbolName("description")
                public final external override fun toString(): kotlin.String
                @kotlin.internal.KsSymbolName("missing")
                public open external fun unqualified(buffer: ByteArray): kotlin.Unit
                @kotlin.internal.KsSymbolName("defaulted")
                public open external fun defaulted(size: kotlin.Int = 1): kotlin.Unit
                @kotlin.internal.KsSymbolName("duplicate")
                public open external fun duplicate(): kotlin.Unit
                @kotlin.internal.KsSymbolName("duplicate")
                public open external fun duplicate(): kotlin.Unit
            }
            public abstract class Partial {
                @kotlin.internal.KsSymbolName("write_shared")
                public open external fun write(buffer: kotlin.ByteArray): kotlin.Unit
            }
            @kotlin.internal.KsSymbolName("write_shared")
            public external fun example.Stream.write(buffer: kotlin.Int): kotlin.Unit
            """
        _ = ctx.sourceManager.addFile(path: "actual-source.kt", contents: Data(source.utf8), origin: .bundledStdlib)
        for (path, origin) in [("user.kt", SourceOrigin.user), ("residual.kt", .residualStdlib)] {
            _ = ctx.sourceManager.addFile(path: path, contents: Data("""
                package example
                public class Unowned {
                    @kotlin.internal.KsSymbolName("unowned")
                    public open external fun write(buffer: kotlin.ByteArray): kotlin.Unit
                }
                """.utf8), origin: origin)
        }
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let i = ctx.interner
        let owner = ["example", "Stream"].map(i.intern)
        let unit = BundledLinkedNominalType(["kotlin", "Unit"].map(i.intern))
        let int = BundledLinkedNominalType(["kotlin", "Int"].map(i.intern))
        let array = BundledLinkedNominalType(["kotlin", "ByteArray"].map(i.intern))
        let listName = ["kotlin", "collections", "List"].map(i.intern)
        let projectedList = BundledLinkedNominalType(listName, arguments: [int], argumentProjections: [.out])
        let invariantList = BundledLinkedNominalType(listName, arguments: [int])
        func signature(_ name: String, _ parameters: [BundledLinkedExtensionParameter] = [],
                       link: String, open: Bool = true, override: Bool = false, final: Bool = false,
                       result: BundledLinkedNominalType? = nil, ownerFQName: [InternedString]? = nil) -> BundledLinkedConcreteMemberSignature {
            BundledLinkedConcreteMemberSignature(ownerFQName: ownerFQName ?? owner, name: i.intern(name),
                parameters: parameters, isOpen: open, isOverride: override, isFinal: final, result: result ?? unit, link: link)
        }
        func buffer(_ type: BundledLinkedNominalType) -> [BundledLinkedExtensionParameter] {
            [BundledLinkedExtensionParameter(name: i.intern("buffer"), type: type)]
        }
        var index = BundledDeclarationIndex.build(ast: ast, symbols: SymbolTable(), types: TypeSystem(),
            sourceManager: ctx.sourceManager, interner: i, includeUserSources: true)
        let arrayKey = signature("write", buffer(array), link: "write_shared")
        let listKey = signature("write", buffer(projectedList), link: "write_shared")
        #expect(index.containsSourceLinkedConcreteMember(arrayKey))
        #expect(index.containsSourceLinkedConcreteMember(listKey))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(invariantList), link: "write_shared")))
        let partial = ["example", "Partial"].map(i.intern)
        #expect(index.containsSourceLinkedConcreteMember(signature("write", buffer(array), link: "write_shared", ownerFQName: partial)))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(projectedList), link: "write_shared", ownerFQName: partial)))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(int), link: "write_shared")))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(array), link: "wrong_link")))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(array), link: "write_shared", open: false)))
        #expect(index.containsSourceLinkedConcreteMember(signature("close", link: "close", override: true)))
        #expect(!index.containsSourceLinkedConcreteMember(signature("close", link: "close")))
        let string = BundledLinkedNominalType(["kotlin", "String"].map(i.intern))
        #expect(index.containsSourceLinkedConcreteMember(signature("toString", link: "description", open: false, override: true, final: true, result: string)))
        #expect(!index.containsSourceLinkedConcreteMember(signature("toString", link: "description", open: true, override: true, result: string)))
        #expect(!index.containsSourceLinkedConcreteMember(signature("unqualified", buffer(array), link: "missing")))
        #expect(!index.containsSourceLinkedConcreteMember(signature("defaulted", [.init(name: i.intern("size"), type: int)], link: "defaulted")))
        #expect(!index.containsSourceLinkedConcreteMember(signature("duplicate", link: "duplicate")))
        #expect(!index.containsSourceLinkedConcreteMember(signature("write", buffer(array), link: "unowned", ownerFQName: ["example", "Unowned"].map(i.intern))))
        let coarse = BundledMemberKey(ownerFQName: owner, name: i.intern("write"), arity: 1)
        var importedOnly = BundledDeclarationIndex.empty
        importedOnly.insertImportedStdlibSymbols(keys: [coarse])
        #expect(importedOnly.contains(coarse))
        #expect(!importedOnly.containsSourceLinkedConcreteMember(arrayKey))
        #expect(!importedOnly.containsSourceLinkedConcreteMember(listKey))
        index.insert(coarse)
        index.insertImportedStdlibSymbols(keys: [coarse])
        #expect(index.containsSourceLinkedConcreteMember(arrayKey))
        #expect(index.containsSourceLinkedConcreteMember(listKey))
    }
}

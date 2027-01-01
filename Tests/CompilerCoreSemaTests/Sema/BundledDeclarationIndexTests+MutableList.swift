@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledDeclarationIndexTests {
    @Test(arguments: ["removeAll", "retainAll"])
    func mutableListBulkCallsUseTheDeclaredMemberAndExtensionSignatures(name: String) throws {
        let context = try mutableListOverloads(name: name)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let member = try #require(context.symbol("kotlin.collections.MutableList." + name))
        let interner = context.interner
        let calls = memberCallExprIDs(named: name, in: ast, interner: interner)
        try #require(calls.count == 5)
        let carriers = ["Collection", "Array", "Sequence", "Iterable", "predicate"]
        for (call, carrier) in zip(calls, carriers) {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.parameterMapping == [0: 0])
            let id = binding.chosenCallee
            let symbol = try #require(symbols.symbol(id))
            #expect(symbols.isSourceBackedSymbol(id))
            let signature = try #require(symbols.functionSignature(for: id))
            let receiver = try #require(signature.receiverType)
            let owner = try #require(resolveClassTypeSymbol(receiver, sema: sema)?.symbol)
            let isMember = carrier == "Collection"
            let isPredicate = carrier == "predicate"
            let expectedOwner = isMember || isPredicate ? "MutableList" : "MutableCollection"
            #expect(owner.fqName.map(interner.resolve) == ["kotlin", "collections", expectedOwner])
            #expect((id == member) == isMember)
            if !isMember {
                #expect(symbol.fqName.map(interner.resolve) == ["kotlin", "collections", name])
            }
            let parameter = try #require(signature.parameterTypes.first)
            if isPredicate {
                guard case let .functionType(callback) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected a predicate argument")
                    continue
                }
                #expect(callback.params.count == 1)
                #expect(callback.returnType == sema.types.booleanType)
            } else {
                let type = try #require(resolveClassTypeSymbol(parameter, sema: sema)?.symbol)
                #expect(interner.resolve(type.name) == carrier)
            }
        }
    }

    @Test(arguments: ["removeAll", "retainAll"])
    func mutableListSyntheticDuplicateReportsTheBundledMemberCollision(name: String) throws {
        let context = try mutableListOverloads(name: name)
        let sema = try #require(context.sema)
        let symbols = sema.symbols
        let member = try #require(context.symbol("kotlin.collections.MutableList." + name))
        let info = try #require(symbols.symbol(member))
        let signature = try #require(symbols.functionSignature(for: member))
        let owner = try #require(symbols.parentSymbol(for: member))
        let duplicate = symbols.define(
            kind: .function, name: info.name, fqName: info.fqName,
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        symbols.setParentSymbol(owner, for: duplicate)
        symbols.setFunctionSignature(signature, for: duplicate)
        let diagnostics = DiagnosticEngine()
        sema.bundledIndex.warnSyntheticOverlaps(
            symbols: symbols, types: sema.types, diagnostics: diagnostics,
            interner: context.interner, sourceManager: context.sourceManager
        )
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == 1)
        #expect(warnings.first?.message.contains("'\(name)' on 'kotlin.collections.MutableList' (arity 1)") == true)
    }

    @Test
    func mutableListBareCallsStillUseInheritedCollectionMembers() throws {
        let context = try semaContext(from: """
        fun <T> mutate(list: MutableList<T>, group: Collection<T>) {
            list.removeAll(elements = group)
            list.retainAll(group)
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        for name in ["removeAll", "retainAll"] {
            #expect(context.symbol("kotlin.collections.MutableList." + name) == nil)
            let member = try #require(context.symbol("kotlin.collections.MutableCollection." + name))
            #expect(sema.symbols.externalLinkName(for: member) == "__kk_mutable_collection_\(name)_throwing")
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
        }
    }

    private func mutableListOverloads(name: String) throws -> CompilationContext {
        let context = makeContextFromSource("""
        fun <T> mutate(list: MutableList<T>, group: Collection<T>, array: Array<T>,
                       sequence: Sequence<T>, items: Iterable<T>, test: (T) -> Boolean) {
            list.\(name)(elements = group)
            list.\(name)(array)
            list.\(name)(elements = sequence)
            list.\(name)(items)
            list.\(name)(predicate = test)
        }
        """)
        let declarations = """
        package kotlin.collections
        interface MutableList<E> : List<E>, MutableCollection<E> {
            override fun iterator(): MutableIterator<E>
            override external fun \(name)(elements: Collection<out E>): Boolean
        }
        external fun <T> MutableCollection<in T>.\(name)(elements: Array<out T>): Boolean
        external fun <T> MutableCollection<in T>.\(name)(elements: Sequence<T>): Boolean
        external fun <T> MutableCollection<in T>.\(name)(elements: Iterable<T>): Boolean
        external fun <T> MutableList<T>.\(name)(predicate: (T) -> Boolean): Boolean
        external fun <T> MutableIterable<T>.\(name)(predicate: (T) -> Boolean): Boolean
        """
        _ = context.sourceManager.addFile(path: "Mutations.kt", contents: Data(declarations.utf8), origin: .bundledStdlib)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(context.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty)
        return context
    }
}

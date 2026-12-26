@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledBuiltinExtensionOwnerTests {
    @Test
    func bundledStructuralStringAndPrimitiveCharUseCanonicalOwners() throws {
        let (index, ctx) = try index([
            """
            package kotlin.io
            fun String.zero() = 0
            fun String.zero(count: Int) = count
            fun kotlin.String.qualified() = 0
            fun Char.primitiveControl() = 0
            val String?.nullableProperty: Int get() = 0
            """,
        ])
        let types = TypeSystem()
        let symbols = SymbolTable()
        let string = ["kotlin", "String"].map(ctx.interner.intern)
        let char = ["kotlin", "Char"].map(ctx.interner.intern)
        #expect(BundledDeclarationIndex.receiverOwnerFQName(
            for: types.stringType, symbols: symbols, types: types, interner: ctx.interner
        ) == string)
        #expect(BundledDeclarationIndex.receiverOwnerFQName(
            for: types.makeNullable(types.stringType), symbols: symbols, types: types, interner: ctx.interner
        ) == string)
        #expect(BundledDeclarationIndex.receiverOwnerFQName(
            for: types.charType, symbols: symbols, types: types, interner: ctx.interner
        ) == char)
        #expect(index.contains(owner: string, name: ctx.interner.intern("qualified"), arity: 0))
        #expect(index.contains(owner: string, name: ctx.interner.intern("nullableProperty"), arity: 0))
        #expect(index.contains(owner: char, name: ctx.interner.intern("primitiveControl"), arity: 0))
        #expect(!index.contains(owner: string, name: ctx.interner.intern("primitiveControl"), arity: 0))

        BundledSyntheticStubRegistration.bundledIndex = index
        defer { BundledSyntheticStubRegistration.clear() }
        for arity in [0, 1, 2] {
            let skips = BundledSyntheticStubRegistration.shouldSkipRegistration(
                declaredOwnerFQName: ["kotlin", "io"].map(ctx.interner.intern),
                receiverType: types.stringType, name: ctx.interner.intern("zero"), arity: arity,
                symbols: symbols, types: types, interner: ctx.interner
            )
            #expect(skips == (arity < 2))
        }
    }

    @Test
    func shadowingClassifiersDoNotClaimKotlinStringOwnership() throws {
        let (index, ctx) = try index([
            """
            package demo.local
            class String
            fun String.localOwner() = 0
            """,
            """
            package demo.imported
            import demo.local.String
            fun String.importedOwner() = 0
            """,
            """
            package demo.aliasImport
            import demo.other.Text as String
            fun String.aliasOwner() = 0
            """,
            """
            package demo.other
            class Text
            """,
            """
            package demo.generic
            fun <String> String.typeParameterOwner() = 0
            """,
        ])
        let string = ["kotlin", "String"].map(ctx.interner.intern)
        let local = ["demo", "local", "String"].map(ctx.interner.intern)
        let other = ["demo", "other", "Text"].map(ctx.interner.intern)
        for method in ["localOwner", "importedOwner", "aliasOwner", "typeParameterOwner"] {
            #expect(!index.contains(owner: string, name: ctx.interner.intern(method), arity: 0))
        }
        #expect(index.contains(owner: local, name: ctx.interner.intern("localOwner"), arity: 0))
        #expect(index.contains(owner: local, name: ctx.interner.intern("importedOwner"), arity: 0))
        #expect(index.contains(owner: other, name: ctx.interner.intern("aliasOwner"), arity: 0))
    }

    private func index(_ sources: [String]) throws -> (BundledDeclarationIndex, CompilationContext) {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        for (number, source) in sources.enumerated() {
            _ = ctx.sourceManager.addFile(
                path: "__bundled_owner_\(number).kt", contents: Data(source.utf8), origin: .bundledStdlib
            )
        }
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return (BundledDeclarationIndex.build(ast: try #require(ctx.ast),
            sourceManager: ctx.sourceManager, interner: ctx.interner), ctx)
    }
}

@Suite("Sema.BundledStdlibPackageSelection")
struct BundledStdlibPackageSelectionTests {
    @Test
    func bundledAliasMemberCallRemainsValid() throws {
        let sources = [
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent
            public typealias LegacyReceiverAlias = kotlin.concurrent.atomics.AtomicInt
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent.atomics
            public typealias CanonicalReceiverAlias = AtomicInt
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent

            fun main() {
                val value = LegacyReceiverAlias(1)
                value.fetchAndIncrement()
            }
            """,
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            package kotlin.concurrent.atomics

            fun main() {
                val value = CanonicalReceiverAlias(1)
                value.fetchAndIncrement()
            }
            """
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            for path in paths.suffix(2) {
                let call = try #require(memberCallExprIDs(
                    named: "fetchAndIncrement",
                    in: ast,
                    path: path,
                    ctx: ctx,
                    interner: ctx.interner
                ).first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(ctx.interner.resolve(symbol.name) == "fetchAndIncrement")
            }
        }
    }

}

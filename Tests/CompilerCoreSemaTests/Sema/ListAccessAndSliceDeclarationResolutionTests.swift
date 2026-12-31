@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ListElementAtOrElseDeclarationTests {
    @Test
    func mapsNamedDefaultAndIndexToTheirDeclaredParameters() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.elementAtOrElse(index: Int, defaultValue: (Int) -> Int): Int =
            defaultValue(index)

        fun access(values: List<Int>): Int =
            values.elementAtOrElse(defaultValue = { it + 1 }, index = 2)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "elementAtOrElse"
        }
        #expect(bindings.count == 1)
        let binding = try #require(bindings.first)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }
}

@Suite
struct ListGetOrElseDeclarationTests {
    @Test
    func mapsNamedDefaultAndIndexToTheDeclaredParameters() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.getOrElse(index: Int, defaultValue: (Int) -> Int): Int = defaultValue(index)

        fun access(values: List<Int>): Int = values.getOrElse(defaultValue = { it + 1 }, index = 2)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "getOrElse"
        }
        #expect(bindings.count == 1)
        let binding = try #require(bindings.first)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }

    @Test
    func rejectsAnUnknownCallbackLabelDespiteTheVisibleDeclaration() throws {
        _ = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.getOrElse(index: Int, defaultValue: (Int) -> Int): Int = defaultValue(index)

        fun access(values: List<Int>): Int = values.getOrElse(index = 2, wrong = { it + 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }
}

@Suite
struct ListSliceOverloadResolutionTests {
    private static let rangeShape = "package kotlin.ranges; class IntRange"
    private static let sliceDeclarations = """
    package kotlin.collections

    fun <T> List<T>.slice(indices: IntRange): List<T> = this
    fun <T> List<T>.slice(indices: Iterable<Int>): List<T> = this
    """

    @Test
    func doesNotIgnoreAnUndeclaredSliceArgumentLabel() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun invalid(list: List<Int>, indices: IntRange): List<Int> = list.slice(wrong = indices)
        """], expecting: [.error(atLeast: true)])
        let sema = try #require(ctx.sema)
        let slice = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        #expect(!sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == slice
        })
    }

    @Test
    func distinguishesDeclaredRangeAndIterableSliceParameters() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun ranged(list: List<String>, indices: IntRange): List<String> = list.slice(indices = indices)
        fun many(list: List<String>, indices: Iterable<Int>): List<String> = list.slice(indices)
        """])
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        let chosen = sema.bindings.callBindings.values.map(\.chosenCallee).filter {
            sema.symbols.symbol($0)?.fqName == fqName
        }
        #expect(Set(chosen).count == 2)
        let names = chosen.compactMap { id -> String? in
            guard let parameter = sema.symbols.functionSignature(for: id)?.parameterTypes.first,
                  case let .classType(classType) = sema.types.kind(of: parameter),
                  let symbol = sema.symbols.symbol(classType.classSymbol)
            else { return nil }
            return ctx.interner.resolve(symbol.name)
        }
        #expect(Set(names) == ["IntRange", "Iterable"])
    }

    @Test
    func lexicalListSliceStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: ["""
        fun List<Int>.slice(marker: String): String = marker
        fun selected(list: List<Int>): String = list.slice(marker = "local")
        """])
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("slice")
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == [name]
        })
    }

}

@Suite
struct ListTakeLastWhileDeclarationTests {
    @Test
    func ordinaryPredicateOverloadDoesNotUseDeferredHOFMarker() throws {
        let context = try semaContext(from: """
        package sample
        private fun List<Int>.takeLastWhile(predicate: (Int) -> Boolean): String =
            if (predicate(1)) "yes" else "no"
        fun tail(values: List<Int>): String = values.takeLastWhile { it < 3 }
        fun safe(values: List<Int>?): String? = values?.takeLastWhile { it < 3 }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return context.interner.resolve(name) == "takeLastWhile"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let args: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, values, _), let .safeMemberCall(_, _, _, values, _):
                args = values
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName.map(context.interner.resolve) == ["sample", "takeLastWhile"])
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(args[0].expr))
        }
    }
}

@Suite
struct MutableListIndexedRemoveDeclarationTests {
    private func context(_ source: String) -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/IndexedRemove.kt", contents: Data("""
            package kotlin.collections
            @Deprecated("Use removeAt(index) instead.", ReplaceWith("removeAt(index)"), level = DeprecationLevel.ERROR)
            public external fun <T> MutableList<T>.remove(index: Int): T
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test
    func namedIndexUsesOrdinaryDeclarationForDirectAndSafeReceivers() throws {
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun direct(list: MutableList<Int>): Int = list.remove(index = 1)
            fun safe(list: MutableList<Int>?): Int? = list?.remove(index = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertRemoveOwners(in: ctx, owner: ["kotlin", "collections", "remove"], result: \.intType)
    }

    @Test
    func namedIndexPreservesLexicalExtensionPrecedence() throws {
        let ctx = context("""
            package probe
            fun MutableList<Int>.remove(index: Int): String = "local"
            fun direct(list: MutableList<Int>): String = list.remove(index = 1)
            fun safe(list: MutableList<Int>?): String? = list?.remove(index = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertRemoveOwners(in: ctx, owner: ["probe", "remove"], result: \.stringType)
    }

    @Test(arguments: [false, true])
    func namedIndexReportsDeprecation(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(index = 1)" : "list.remove(index = 1)"
        let ctx = context("fun invalid(list: \(receiver)) { \(call) }")
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })
    }

    @Test(arguments: [false, true])
    func namedIndexRejectsIncompatibleArgument(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(index = \"bad\")" : "list.remove(index = \"bad\")"
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun invalid(list: \(receiver)) { \(call) }
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        try assertNoRemoveBinding(in: ctx)
    }

    @Test(arguments: [false, true])
    func invalidLabelCannotSelectTheIndexedExtension(safe: Bool) throws {
        let receiver = safe ? "MutableList<Int>?" : "MutableList<Int>"
        let call = safe ? "list?.remove(position = 1)" : "list.remove(position = 1)"
        let ctx = context("""
            @file:Suppress("DEPRECATION_ERROR")
            fun invalid(list: \(receiver)) { \(call) }
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        try assertNoRemoveBinding(in: ctx)
    }

    private func assertNoRemoveBinding(in ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let calls = try removeCalls(in: ctx)
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.callableTarget(for: call) == nil)
    }

    @Test
    func positionalAndNamedElementCallsKeepTheMemberResult() throws {
        let ctx = context("""
            fun positional(list: MutableList<Int>): Boolean = list.remove(1)
            fun named(list: MutableList<Int>): Boolean = list.remove(element = 1)
            fun safe(list: MutableList<Int>?): Boolean? = list?.remove(element = 1)
            """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let calls = try removeCalls(in: ctx)
        try #require(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let name = callee.fqName.map(ctx.interner.resolve).joined(separator: ".")
            let range = try #require(ctx.ast?.arena.exprRange(call))
            #expect(signature.returnType == sema.types.booleanType, "\(ctx.sourceManager.slice(range)) resolved to \(name)")
            #expect(binding.parameterMapping == [0: 0])
        }
    }

    private func removeCalls(in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                return ctx.sourceManager.origin(of: range.start.file) == .user
                    && ctx.interner.resolve(name) == "remove" ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }
    }

    private func assertRemoveOwners(
        in ctx: CompilationContext, owner: [String], result: KeyPath<TypeSystem, TypeID>
    ) throws {
        let calls = try removeCalls(in: ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == owner.map(ctx.interner.intern))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            let expected = sema.types[keyPath: result]
            if case .safeMemberCall = ast.arena.expr(call) {
                #expect(sema.bindings.exprType(for: call) == sema.types.makeNullable(expected))
            } else {
                #expect(sema.bindings.exprType(for: call) == expected)
            }
        }
    }
}

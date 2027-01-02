@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct ZipIterableProjectionTests {
    @Test
    func usesDeclaredIterableElementInsteadOfSubtypeGenericSlot() throws {
        let ctx = try semaContext(from: """
        class FixedItems<Marker> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "s").iterator()
        }

        fun transform(items: List<Int>, rhs: FixedItems<Boolean>): List<Int> =
            items.zip(rhs) { left, right -> left + (right?.length ?: 0) }

        fun pairs(items: List<Int>, rhs: FixedItems<Boolean>): List<Pair<Int, String?>> =
            items.zip(rhs)

        fun arrayControl(items: List<Int>, rhs: Array<String>): List<Int> =
            items.zip(rhs) { left, right -> left + right.length }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ids = memberCallExprIDs(
            named: "zip",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 3)
        for id in ids {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }
}

extension ZipIterableProjectionTests {
    private func bundledZipContext(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        let declarations = """
        package kotlin.collections
        public external fun <T, R> Iterable<T>.zip(other: Iterable<R>): List<Pair<T, R>>
        public external fun <T, R, V> Iterable<T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V>
        public external fun <T, R> Iterable<T>.zip(other: Array<out R>): List<Pair<T, R>>
        public external fun <T, R, V> Iterable<T>.zip(other: Array<out R>, transform: (T, R) -> V): List<V>
        """
        _ = ctx.sourceManager.addFile(
            path: "__bundled_kotlin/collections/ZipProjectionFixture.kt",
            contents: Data(declarations.utf8), origin: .bundledStdlib
        )
        try runSema(ctx)
        return ctx
    }

    @Test func arrayRHSUsesDeclaredArrayParameter() throws {
        let ctx = try bundledZipContext("""
        fun pair(xs: List<Int>, ys: Array<String>): List<Pair<Int, String>> = xs.zip(ys)
        fun typed(xs: List<Int>, ys: Array<String>, f: (Int, String) -> String): List<String> = xs.zip(ys, f)
        fun contextual(xs: List<Int>, ys: Array<String>): List<String> = xs.zip(ys) { _, y -> y }
        fun iterable(xs: List<Int>, ys: List<String>): List<Pair<Int, String>> = xs.zip(ys)
        """)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let declarations = sema.bindings.callBindings.values.compactMap { binding -> [InternedString]? in
            guard sema.symbols.isSourceBackedSymbol(binding.chosenCallee),
                  let function = sema.symbols.symbol(binding.chosenCallee),
                  function.fqName == ["kotlin", "collections", "zip"].map(ctx.interner.intern),
                  let parameter = sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.first
            else { return nil }
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            return resolveClassTypeSymbol(parameter, sema: sema)?.symbol.fqName
        }
        #expect(declarations.filter { $0 == ["kotlin", "Array"].map(ctx.interner.intern) }.count == 3)
        #expect(declarations.filter { $0 == ["kotlin", "collections", "Iterable"].map(ctx.interner.intern) }.count == 1)
    }

    @Test func arrayRHSRejectsIncompatibleArgumentsAndLabels() throws {
        let ctx = try bundledZipContext("""
        fun wrongType(xs: List<Int>, ys: Array<String>, f: (String, String) -> String) = xs.zip(ys, f)
        fun wrongArity(xs: List<Int>, ys: Array<String>, f: (Int) -> String) = xs.zip(ys, f)
        fun wrongLabel(xs: List<Int>, ys: Array<String>) = xs.zip(items = ys)
        fun primitiveArray(xs: List<Int>, ys: IntArray) = xs.zip(ys)
        fun nullableArray(xs: List<Int>, ys: Array<String>?) = xs.zip(ys)
        fun tooMany(xs: List<Int>, ys: Array<String>, f: (Int, String) -> String) = xs.zip(ys, f, 1)
        """)
        #expect(ctx.errorDiagnostics.count == 6)
    }

    @Test func arrayRHSLexicalOverloadAndSafeReceiverRemainValid() throws {
        let local = try bundledZipContext("""
        package probe
        fun List<Int>.zip(other: Array<String>, transform: (String, String) -> String): String = "local"
        fun local(xs: List<Int>, ys: Array<String>, f: (String, String) -> String): String = xs.zip(ys, f)
        """)
        #expect(local.errorDiagnostics.isEmpty)
        let sema = try #require(local.sema)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == ["probe", "zip"].map(local.interner.intern)
        })
        let safe = try bundledZipContext("""
        fun safe(xs: List<Int>?, ys: Array<String>): List<Pair<Int, String>>? = xs?.zip(ys)
        fun safeTransform(xs: List<Int>?, ys: Array<String>): List<String>? = xs?.zip(ys) { _, y -> y }
        """)
        #expect(safe.errorDiagnostics.isEmpty)
    }
}

extension ZipIterableProjectionTests {
    @Test func safeArrayRHSBindsOrdinaryArrayOverloadAndLexicalControl() throws {
        let ctx = try bundledZipContext("""
        package probe
        fun pair(xs: List<Int>?, ys: Array<String>): List<Pair<Int, String>>? = xs?.zip(ys)
        fun typed(xs: List<Int>?, ys: Array<String>, f: (Int, String) -> String): List<String>? = xs?.zip(ys, f)
        fun contextual(xs: List<Int>?, ys: Array<String>): List<String>? = xs?.zip(ys) { _, y -> y }
        fun iterable(xs: List<Int>?, ys: Iterable<String>): List<Pair<Int, String>>? = xs?.zip(ys)
        fun local(xs: List<Int>?, ys: Array<String>, f: (String, String) -> String): String? {
            fun List<Int>.zip(other: Array<String>, transform: (String, String) -> String): String = "lexical"
            return xs?.zip(ys, f)
        }
        """)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var array = 0, iterable = 0, lexical = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            guard case .safeMemberCall = ast.arena.expr(id) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.types.nullability(of: try #require(sema.bindings.exprType(for: id))) == .nullable)
            if symbol.declSite.flatMap({ ctx.sourceManager.origin(of: $0.start.file) }) == .user {
                #expect(symbol.name == ctx.interner.intern("zip"))
                #expect(signature.returnType == sema.types.stringType)
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                lexical += 1
                continue
            }
            #expect(symbol.fqName == ["kotlin", "collections", "zip"].map(ctx.interner.intern))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            let firstParameter = try #require(signature.parameterTypes.first)
            let owner = try #require(resolveClassTypeSymbol(firstParameter, sema: sema)?.symbol.fqName)
            if owner == ["kotlin", "Array"].map(ctx.interner.intern) {
                array += 1
            } else {
                #expect(owner == ["kotlin", "collections", "Iterable"].map(ctx.interner.intern))
                iterable += 1
            }
            #expect(Array(binding.substitutedTypeArguments.prefix(2)) == [sema.types.intType, sema.types.stringType])
            if signature.parameterTypes.count == 2 {
                #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType, sema.types.stringType])
                #expect(binding.parameterMapping == [0: 0, 1: 1])
            } else {
                #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
                #expect(binding.parameterMapping == [0: 0])
            }
        }
        #expect(array == 3 && iterable == 1 && lexical == 1)
    }

    @Test func safeArrayRHSRejectsInvalidShapesThroughOrdinaryApplicability() throws {
        let ctx = try bundledZipContext("""
        fun wrongType(xs: List<Int>?, ys: Array<String>, f: (String, String) -> String) = xs?.zip(ys, f)
        fun wrongArity(xs: List<Int>?, ys: Array<String>, f: (Int) -> String) = xs?.zip(ys, f)
        fun wrongLabel(xs: List<Int>?, ys: Array<String>) = xs?.zip(items = ys)
        fun primitiveArray(xs: List<Int>?, ys: IntArray) = xs?.zip(ys)
        fun nullableArray(xs: List<Int>?, ys: Array<String>?) = xs?.zip(ys)
        fun tooMany(xs: List<Int>?, ys: Array<String>, f: (Int, String) -> String) = xs?.zip(ys, f, 1)
        """)
        #expect(ctx.errorDiagnostics.count == 6, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard let range = ast.arena.exprRange($0),
                  ctx.sourceManager.origin(of: range.start.file) == .user else { return false }
            guard case .safeMemberCall = ast.arena.expr($0) else { return false }
            return true
        }
        #expect(calls.count == 6)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
    }
}

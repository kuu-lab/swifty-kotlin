@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeTransformParameterTests {
    @Test
    func rejectsUnknownLabelsAndSpreadBeforeBindingBareTransforms() throws {
        let ctx = try semaContext(from: """
            fun indexed(i: Int, n: Long): Long = n
            fun convert(c: Char): Char? = c
            fun a(): List<Long> = (1L..8L).mapIndexed(other = { i, n -> n })
            fun b(): List<Char> = ('a'..'z').mapNotNull(other = { n -> n })
            fun c(): List<Long>? = (1L..8L)?.mapIndexed(other = { i, n -> n })
            fun d(): List<Char>? = ('a'..'z')?.mapNotNull(other = { n -> n })
            fun e(): List<Long> = (1L..8L).mapIndexed(callback = ::indexed)
            fun f(): List<Char> = ('a'..'z').mapNotNull(callback = ::convert)
            fun g(): List<Long>? = (1L..8L)?.mapIndexed(callback = ::indexed)
            fun h(): List<Char>? = ('a'..'z')?.mapNotNull(callback = ::convert)
            fun i(fs: Array<(Int, Long) -> Long>) = (1L..8L).mapIndexed(*fs)
            fun j(fs: Array<(Char) -> Char?>) = ('a'..'z').mapNotNull(*fs)
            """, expecting: [
                .error("KSWIFTK-SEMA-0024", containing: "mapIndexed", count: 5),
                .error("KSWIFTK-SEMA-0024", containing: "mapNotNull", count: 5),
            ])
        let sema = try #require(ctx.sema)
        for call in try transformCalls(ctx) {
            #expect(sema.bindings.callBinding(for: call.id) == nil)
            #expect(sema.bindings.exprType(for: call.id) == sema.types.errorType)
        }
    }

    @Test
    func namedTrailingAndReferenceCallsPreserveElementTypes() throws {
        let ctx = try semaContext(from: """
            fun indexed(i: Int, n: Long): Long = n
            fun convert(c: Char): Char? = c
            fun a(): List<Long> = (1L..8L).mapIndexed(transform = { i, n -> n })
            fun b(): List<Char> = ('a'..'z').mapNotNull(transform = { n -> n })
            fun c(): List<Long>? = (1L..8L)?.mapIndexed(transform = { i, n -> n })
            fun d(): List<Char>? = ('a'..'z')?.mapNotNull(transform = { n -> n })
            fun e(): List<Long> = (1L..8L).mapIndexed(transform = ::indexed)
            fun f(): List<Char> = ('a'..'z').mapNotNull(transform = ::convert)
            fun g(): List<Long>? = (1L..8L)?.mapIndexed(transform = ::indexed)
            fun h(): List<Char>? = ('a'..'z')?.mapNotNull(transform = ::convert)
            fun i(): List<Long> = (1L..8L).mapIndexed { _, n -> n }
            fun j(): List<Char> = ('a'..'z').mapNotNull { it }
            """)
        let sema = try #require(ctx.sema)
        for call in try transformCalls(ctx) {
            let type = try #require(sema.bindings.exprType(for: call.id))
            guard case let .classType(list) = sema.types.kind(of: type) else {
                Issue.record("Expected List result")
                continue
            }
            #expect(list.args == [.out(call.indexed ? sema.types.longType : sema.types.charType)])
            #expect(list.nullability == (call.safe ? .nullable : .nonNull))
        }
    }

    private func transformCalls(_ ctx: CompilationContext) throws -> [(id: ExprID, indexed: Bool, safe: Bool)] {
        let ast = try #require(ctx.ast)
        let indexed = ctx.interner.intern("mapIndexed")
        let notNull = ctx.interner.intern("mapNotNull")
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, Bool, Bool)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.exprs[index] {
            case let .memberCall(_, name, _, _, _) where name == indexed || name == notNull:
                return (id, name == indexed, false)
            case let .safeMemberCall(_, name, _, _, _) where name == indexed || name == notNull:
                return (id, name == indexed, true)
            default:
                return nil
            }
        }
        #expect(calls.count == 10)
        return calls
    }

    @Test
    func memberAndExtensionOwnTheirParameterNamesInSourceAndLibraries() throws {
        let declarations = """
            package kotlin.ranges
            class LongRange { fun mapIndexed(other: (Int, Long) -> Long): Long = other(0, 1L) }
            class CharRange
            fun CharRange.mapNotNull(other: (Char) -> Char): Char = other('a')
            """
        let calls = """
            fun member(r: LongRange, f: (Int, Long) -> Long): Long = r.mapIndexed(other = f)
            fun extensionCall(r: CharRange, f: (Char) -> Char): Char = r.mapNotNull(other = f)
            """
        let invalid = calls.replacingOccurrences(of: "other =", with: "transform =")
        let errors: [ExpectedDiagnostic] = [.error("KSWIFTK-SEMA-0002", count: 2)]
        try checkDeclaredCalls(kirContext(from: declarations + "\n" + calls))
        _ = try semaContext(from: declarations + "\n" + invalid, expecting: errors)
        try withCompiledLibrary(
            source: declarations, moduleName: "RangeParameterProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            let imports = """
                package client
                import kotlin.ranges.LongRange
                import kotlin.ranges.CharRange
                import kotlin.ranges.mapNotNull
                """
            for (source, valid) in [(calls, true), (invalid, false)] {
                try withTemporaryFile(contents: imports + "\n" + source) { input in
                    let ctx = makeCompilationContext(
                        inputs: [input], searchPaths: [library],
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    if valid {
                        try runToKIR(ctx)
                        assertExpectedDiagnostics([], in: ctx)
                        try checkDeclaredCalls(ctx)
                    } else {
                        try runSema(ctx)
                        assertExpectedDiagnostics(errors, in: ctx)
                    }
                }
            }
        }
    }

    private func checkDeclaredCalls(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, fqName) in [
            ("member", "kotlin.ranges.LongRange.mapIndexed"),
            ("extensionCall", "kotlin.ranges.mapNotNull"),
        ] {
            let target = try #require(ctx.symbol(fqName))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            let bindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == target }
            try #require(bindings.count == 1)
            #expect(bindings[0].parameterMapping == [0: 0])
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            try #require(function.params.count == 2)
            let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction, symbol == target else { return nil }
                return args
            }
            try #require(calls.count == 1)
            try #require(calls[0].count == 2)
            #expect(calls[0].compactMap { kir.arena.expr($0) } == function.params.map { .symbolRef($0.symbol) })
        }
    }
}

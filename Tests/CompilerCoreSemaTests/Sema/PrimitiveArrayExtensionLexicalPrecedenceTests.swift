@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveArrayExtensionLexicalPrecedenceTests {
    private func context(_ user: String) -> CompilationContext {
        let ctx = makeContextFromSource(user, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/PrimitiveArrayHOF.kt", contents: Data("""
            package kotlin.collections
            public external fun <R> IntArray.flatMap(transform: (Int) -> Iterable<R>): List<R>
            public external fun IntArray.maxOf(selector: (Int) -> Int): Int
            public external fun <R> UIntArray.flatMap(transform: (UInt) -> Iterable<R>): List<R>
            public fun LongArray.sumOf(selector: (Long) -> Long): Long = 0L
            public fun IntArray.copyInto(destination: IntArray, destinationOffset: Int): IntArray = destination
            """.utf8), origin: .bundledStdlib)
        return ctx
    }

    @Test
    func applicableLexicalPrimitiveArrayExtensionsWinForDirectAndSafeCalls() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (Int) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (Int) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): String = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): String = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): String? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): String? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["probe"], count: 4)
    }

    @Test
    func inapplicableLexicalExtensionsFallThroughToBundledDeclarations() throws {
        let ctx = context("""
            package probe
            fun IntArray.flatMap(transform: (String) -> List<Int>): String = "local"
            fun IntArray.maxOf(selector: (String) -> Int): String = "local"
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 2)
    }

    @Test
    func declaredPrimitiveArrayFunctionsRemainAvailableForDirectAndSafeCalls() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (Int) -> List<Int>): List<Int> = a.flatMap(f)
            fun max(a: IntArray, f: (Int) -> Int): Int = a.maxOf(f)
            fun flatSafe(a: IntArray?, f: (Int) -> List<Int>): List<Int>? = a?.flatMap(f)
            fun maxSafe(a: IntArray?, f: (Int) -> Int): Int? = a?.maxOf(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 4)
    }

    @Test
    func incompatibleCallbackTypesStillFail() throws {
        let ctx = context("""
            fun flat(a: IntArray, f: (String) -> List<Int>) = a.flatMap(f)
            fun max(a: IntArray, f: (String) -> Int) = a.maxOf(f)
            """)
        try? runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0473" }.count == 2)
    }

    @Test
    func namedLabelMismatchKeepsBundledArrayExtension() throws {
        let ctx = context("""
            package probe
            private fun LongArray.sumOf(operation: (Long) -> Long): Long = 9L
            fun standard(a: LongArray): Long = a.sumOf(selector = { 3L })
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 1, names: ["sumOf"])
    }

    @Test(arguments: [true, false])
    func multipleArgumentsChooseTheViableLexicalTier(argumentFitsNearer: Bool) throws {
        let parameter = argumentFitsNearer ? "Int" : "String"
        let ctx = context("""
            package probe
            private fun IntArray.copyInto(
                destination: IntArray, destinationOffset: \(parameter), useDefaults: Boolean = true
            ): IntArray = destination
            fun use(a: IntArray, b: IntArray) = a.copyInto(b, destinationOffset = 1)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(
            ctx, package: argumentFitsNearer ? ["probe"] : ["kotlin", "collections"],
            count: 1, names: ["copyInto"]
        )
    }

    @Test(arguments: [true, false])
    func suspendTierRetainsOrdinaryContextCheck(isSuspendCaller: Bool) throws {
        let modifier = isSuspendCaller ? "suspend " : ""
        let ctx = context("""
            package probe
            private suspend fun IntArray.copyInto(
                destination: IntArray, destinationOffset: Int, flag: Boolean = false
            ): IntArray = destination
            \(modifier)fun use(a: IntArray, b: IntArray): IntArray = a.copyInto(b, destinationOffset = 1)
            """)
        if isSuspendCaller {
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try assertOwners(ctx, package: ["probe"], count: 1, names: ["copyInto"])
        } else {
            try? runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0308" })
        }
    }

    @Test
    func unsignedPrimitiveArrayFlatMapBindsBundledDeclaration() throws {
        let ctx = context("""
            fun flat(a: UIntArray, f: (UInt) -> List<Int>): List<Int> = a.flatMap(f)
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try assertOwners(ctx, package: ["kotlin", "collections"], count: 1)
    }

    private func assertOwners(
        _ ctx: CompilationContext, package: [String], count: Int,
        names: Set<String> = ["flatMap", "maxOf"]
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: [[String]] = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            let range: SourceRange
            switch expression {
            case let .memberCall(_, callee, _, _, site), let .safeMemberCall(_, callee, _, _, site):
                (name, range) = (callee, site)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  names.contains(ctx.interner.resolve(name))
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.append(Array(selected.fqName.dropLast()).map(ctx.interner.resolve))
        }
        #expect(owners.count == count)
        #expect(owners.allSatisfy { $0 == package })
    }
}

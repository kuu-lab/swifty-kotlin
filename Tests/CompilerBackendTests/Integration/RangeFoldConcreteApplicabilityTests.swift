@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeFoldConcreteApplicabilityTests {
    private static let invalid = """
        fun badElement(op:(String,String)->String):Any=(1L..3L).fold("s",op)
        fun badIndex(op:(String,String,Char)->String):Any=('a'..'c').foldIndexed("s",op)
        fun badBoth(op:(String,String,Int)->String):Any=('a'..'c').foldIndexed("s",op)
        fun badInit(op:(String,Long)->String):Any=(1L..3L).fold(0,op)
        fun badRepeat(op:(String,Long)->Int):Any=(1L..3L).fold("s",op)
        fun badSafe(op:(Any,String)->Any):Any?=(1L..3L)?.fold(0,op)
        fun badNamed(op:(Any,String)->Any):Any=(1L..3L).fold(operation=op,initial=0)
        const val N = 0
        fun constant(op:(Long,Long)->Long):Any=(1L..3L).fold(N,op)
        fun variable(n:Int,op:(Long,Long)->Long):Any=(1L..3L).fold(n,op)
        fun local(op:(Long,Long)->Long):Any { val n=0; return (1L..3L).fold(n,op) }
        fun byteConst(op:(Byte,Long)->Byte):Any=(1L..3L).fold(N,op)
        fun cast(o:(Long,Long)->Long):Any=(1L..3L).fold(0 as Int,o)
        """
    private static let valid = """
        fun valid(op:(String,Long)->String):Any=(1L..3L).fold("s",op)
        fun validWide(op:(Any,Number)->Any):Any=(1L..3L).fold(0,op)
        fun validIndex(op:(Number,Any,Char)->Any):Any=('a'..'c').foldIndexed("s",op)
        fun validReceiver(op:Any.(Long)->Any):Any=(1L..3L).fold(0,op)
        fun validWiden(op:(Any,Long)->String):Any=(1L..3L).fold(0,op)
        fun validSafe(op:(Any,Long)->Any):Any?=(1L..3L)?.fold(0,op)
        fun validNamed(op:(Any,Long)->Any):Any=(1L..3L).fold(operation=op,initial=0)
        fun initialLiteral(op:(Long,Long)->Long):Any=(1L..3L).fold(0,op)
        fun initialByte(op:(Byte,Long)->Byte):Any=(1L..3L).fold(0,op)
        fun initialShort(op:(Short,Long)->Short):Any=(1L..3L).fold(0,op)
        fun initialUInt(op:(UInt,Long)->UInt):Any=(1L..3L).fold(0u,op)
        fun <R:Any> deferred(op:(R,Long)->R,initial:R):Any=(1L..3L).fold(initial,op)
        fun conditional(flag:Boolean,op:(Long,Long)->Long):Any=(1L..3L).fold(if(flag) 0 else 1,op)
        fun withNull(op:(String?,Long)->String?):Any?=(1L..3L).fold(null,op)
        fun ref(acc:Any,element:Long):Any=acc
        fun reference():Any=(1L..3L).fold(0,::ref)
        fun lambda():Any=(1L..3L).fold(0){a,b->a}
        fun branch(flag:Boolean,op:(String,Long)->String):Any=(1L..3L).fold("a",if(flag) op else {a,b->a})
        fun justBranches(flag:Boolean):Any=(1L..3L).fold("a",if(flag) {a:String,b:Long->a} else {a:String,b:Long->a})
        fun <T> factory(value:T):T=value
        fun genericCall(op:(String,Long)->String):Any=(1L..3L).fold("a",factory(op))
        fun contextInitialExpression(op:(Long,Long)->Long):Any=(1L..3L).fold(1+2,op)
        """

    @Test
    func concreteCallbackRequiresFixedInputsAndRepeatableAccumulator() throws {
        let invalid = makeContextFromSource(Self.invalid, includeStdlib: false)
        try CompilerTestSupport.runSema(invalid)
        let sema = try #require(invalid.sema)
        let ids = try foldCalls(invalid)
        #expect(ids.count == 12)
        let ast = try #require(invalid.ast)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: 12))
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(ids.compactMap(ast.arena.exprRange)))
        for id in ids {
            #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
            #expect(sema.bindings.callBinding(for: id) == nil)
        }

        let valid = makeContextFromSource(Self.valid, includeStdlib: false)
        try CompilerTestSupport.runSema(valid)
        try #require(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
        let validSema = try #require(valid.sema)
        let types = validSema.types
        let validIDs = try foldCalls(valid)
        #expect(validIDs.count == 20)
        #expect(validIDs.compactMap { validSema.bindings.exprType(for: $0) } == [
            types.stringType, types.anyType, types.anyType, types.anyType, types.anyType,
            types.nullableAnyType, types.anyType,
            types.anyType, types.anyType, types.anyType, types.uintType,
            types.anyType, types.anyType, types.makeNullable(types.stringType), types.anyType, types.anyType,
            types.anyType, types.stringType, types.stringType, types.anyType,
        ])
        #expect(validIDs.allSatisfy { validSema.bindings.callBinding(for: $0) == nil })
    }

    @Test(arguments: [false, true])
    func ordinarySourceAndProjectCallbacksOwnApplicability(imported: Bool) throws {
        let provider = """
            package kotlin.ranges
            class LongRange {
                fun fold(initial: Int, operation: (String,String)->String): String = operation("a","b")
            }
            class CharRange
            fun CharRange.foldIndexed(initial: Int, operation: (String,String,Int)->String): String = operation("a","b",initial)
            """
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("FoldOwners.kklib")
        let providerPath = "/virtual/fold-owner.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "FoldOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ body: String) -> CompilationContext {
            let path = "/virtual/fold-client.kt"
            let source = """
                package client
                import kotlin.ranges.LongRange
                import kotlin.ranges.CharRange
                import kotlin.ranges.foldIndexed
                """ + "\n" + body
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [path] : [providerPath, path],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
            return ctx
        }
        let valid = context("""
            fun a(r:LongRange,op:(String,String)->String):String=r.fold(0,op)
            fun b(r:CharRange,op:(String,String,Int)->String):String=r.foldIndexed(operation=op,initial=1)
            fun c(r:LongRange?,op:(String,String)->String):String?=r?.fold(0,op)
            """)
        try CompilerTestSupport.runSema(valid)
        try #require(!valid.diagnostics.hasError)
        let sema = try #require(valid.sema)
        let expectedOwners = [["kotlin","ranges","LongRange","fold"], ["kotlin","ranges","foldIndexed"],
                              ["kotlin","ranges","LongRange","fold"]]
        let ids = try foldCalls(valid)
        try #require(ids.count == 3)
        for (index, id) in ids.enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(valid.interner.resolve) == expectedOwners[index])
            #expect(symbol.flags.contains(.importedLibrary) == imported)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping == (index == 1 ? [0: 1, 1: 0] : [0: 0, 1: 1]))
            #expect(sema.bindings.exprType(for: id) == (index == 2
                ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
        }
        let bad = context("""
            fun a(r:LongRange,op:(String,Long)->String):String=r.fold(0,op)
            fun b(r:CharRange,op:(Int,String,Char)->String):String=r.foldIndexed(1,op)
            """)
        try CompilerTestSupport.runSema(bad)
        let badSema = try #require(bad.sema)
        let badIDs = try foldCalls(bad)
        let ast = try #require(bad.ast)
        let errors = bad.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(badIDs.count == 2)
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0473"])
        #expect(Set(errors.compactMap(\.primaryRange)) == Set(badIDs.compactMap(ast.arena.exprRange)))
        for id in badIDs {
            #expect(badSema.bindings.callBinding(for: id) == nil)
            #expect(badSema.bindings.exprType(for: id) == badSema.types.errorType)
        }
    }

    private func foldCalls(_ ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { i, expression in
            let member: InternedString
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _): member = name
            default: return nil
            }
            guard ["fold", "foldIndexed"].contains(ctx.interner.resolve(member)) else { return nil }
            return ExprID(rawValue: Int32(i))
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
}

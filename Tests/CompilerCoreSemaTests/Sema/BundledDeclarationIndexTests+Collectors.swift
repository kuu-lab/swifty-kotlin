#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension BundledDeclarationIndexTests {
    @Test
    func astBuildKeepsNominalOwnersConstructorAritiesAndExtensionKinds() throws {
        let path = "__bundled_collector_test.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package demo
        class String
        class Outer(val n: Int) {
            constructor() : this(0)
            class Nested(x: Int, y: Int) { fun member() {} }
            interface Cursor { fun advance() }
            object Named { val value: Int = 1 }
            companion object { fun create() {} }
        }
        interface Top { fun viaTop() }
        object Singleton { fun viaObject() {} }
        fun Outer.Nested.touch(count: Int) {}
        val Outer.Nested.mark: Int get() = 0
        fun String.genuine() {}
        val String.genuineProperty: Int get() = 0
        fun <String> String.shadowedFunction() {}
        val <String> String.shadowedProperty: Int get() = 0
        """.utf8), origin: .bundledStdlib)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let rows: [([String], String, Int)] = [
            (["demo", "Outer"], "<init>", 0),
            (["demo", "Outer"], "<init>", 1),
            (["demo", "Outer", "Nested"], "<init>", 2),
            (["demo", "Outer", "Nested"], "member", 0),
            (["demo", "Outer", "Nested"], "touch", 1),
            (["demo", "Outer", "Nested"], "mark", 0),
            (["demo", "Outer", "Cursor"], "advance", 0),
            (["demo", "Outer", "Named"], "value", 0),
            (["demo", "Outer", "Companion"], "create", 0),
            (["demo", "Top"], "viaTop", 0),
            (["demo", "Singleton"], "viaObject", 0),
            (["demo", "String"], "genuine", 0),
            (["demo", "String"], "genuineProperty", 0),
        ]
        for (owner, name, arity) in rows {
            #expect(index.contains(owner: owner.map(ctx.interner.intern), name: ctx.interner.intern(name), arity: arity))
        }
        let nested = ["demo", "Outer", "Nested"].map(ctx.interner.intern)
        #expect(index.containsSourceTopLevelFunctionExtension(ownerFQName: nested, name: ctx.interner.intern("touch"), arity: 1))
        for name in ["member", "mark"] {
            #expect(!index.containsSourceTopLevelFunctionExtension(ownerFQName: nested, name: ctx.interner.intern(name), arity: 0))
        }
        for owner in [["demo", "String"], ["kotlin", "String"], ["demo"]] {
            for name in ["shadowedFunction", "shadowedProperty"] {
                #expect(!index.contains(owner: owner.map(ctx.interner.intern), name: ctx.interner.intern(name), arity: 0))
            }
        }
    }
}
#endif

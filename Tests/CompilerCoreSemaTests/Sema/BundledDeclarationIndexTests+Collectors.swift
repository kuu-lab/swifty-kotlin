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
            companion object {
                fun create() {}
                var computed: Int
                    get() = 0
                    set(value) { val ignored = value }
            }
        }
        class NamedOwner {
            companion object Factory {
                fun create() {}
                var computed: Int
                    get() = 0
                    set(value) { val ignored = value }
            }
        }
        interface Top { fun viaTop() }
        object Singleton {
            fun viaObject() {}
            var computed: Int
                get() = 0
                set(value) { val ignored = value }
        }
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
            (["demo", "Outer", "Companion"], "computed", 0),
            (["demo", "NamedOwner", "Factory"], "create", 0),
            (["demo", "NamedOwner", "Factory"], "computed", 0),
            (["demo", "Top"], "viaTop", 0),
            (["demo", "Singleton"], "viaObject", 0),
            (["demo", "Singleton"], "computed", 0),
            (["demo", "String"], "genuine", 0),
            (["demo", "String"], "genuineProperty", 0),
        ]
        for (owner, name, arity) in rows {
            #expect(
                index.contains(owner: owner.map(ctx.interner.intern), name: ctx.interner.intern(name), arity: arity),
                "Missing bundled member \(owner.joined(separator: ".")).\(name)/\(arity)"
            )
        }
        let computed = ctx.interner.intern("computed")
        for owner in [["demo", "Outer", "Companion"], ["demo", "NamedOwner", "Factory"], ["demo", "Singleton"]] {
            let fqName = owner.map(ctx.interner.intern)
            #expect(index.containsNominal(fqName: fqName), "Missing bundled nominal \(owner)")
            #expect(
                index.containsSourceComputedMutableMemberProperty(ownerFQName: fqName, name: computed),
                "Missing computed property ownership \(owner)"
            )
        }
        for owner in [["demo", "Outer", ""], ["demo", "NamedOwner", "Companion"], ["demo", "Singleton", "Companion"]] {
            let fqName = owner.map(ctx.interner.intern)
            #expect(!index.containsNominal(fqName: fqName), "Unexpected nominal alias \(owner)")
            #expect(!index.contains(owner: fqName, name: ctx.interner.intern("create"), arity: 0))
            #expect(!index.containsSourceComputedMutableMemberProperty(ownerFQName: fqName, name: computed))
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

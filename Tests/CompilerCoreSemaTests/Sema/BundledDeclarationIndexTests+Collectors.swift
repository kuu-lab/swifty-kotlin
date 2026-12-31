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
    @Test
    func importedDefaultCallsDoNotChangeDeclaredArityOrOtherProvenance() throws {
        let importedPath = "<kswiftk-jvm-import>/demo/Imported.kt"
        let ctx = makeCompilationContext(inputs: [importedPath], includeStdlib: false)
        let imported = """
            package demo
            interface Imported {
                fun defaults(first: Int, second: Int = 0, third: Int = 0)
                fun required(value: Int)
                fun interleaved(first: Int = 0, second: Int)
                fun overloaded(value: Int = 0)
                fun overloaded(value: String)
                fun varargs(vararg values: Int, last: Int = 0)
                fun String.extension(value: Int = 0)
                fun <T> generic(value: T? = null)
                val property: Int
                interface Nested { fun defaults(value: Int = 0) }
                companion object { fun defaults(value: Int = 0) {} }
            }
            open class ClassOwner {
                protected fun protectedCall(value: Int = 0) {}
                private fun privateCall(value: Int = 0) {}
                internal fun internalCall(value: Int = 0) {}
                fun defaults(value: Int = 0) {}
                context(c: String)
                fun contextual(value: Int = 0) {}
            }
            object ObjectOwner { fun defaults(value: Int = 0) {} }
            fun topLevel(value: Int = 0) {}
            """
        try #require(ctx.sourceManager.addGeneratedJVMDeclaration(
            path: importedPath, contents: Data(imported.utf8), provenance: .importedClassfile) != nil)
        for (name, provenance) in [
            ("Projection", JVMSourceProvenance.importedProjection),
            ("Plugin", .pluginGenerated),
            ("Platform", .jdkPlatform),
        ] {
            try #require(ctx.sourceManager.addGeneratedJVMDeclaration(
                path: name + ".kt",
                contents: Data("package demo\nclass \(name) { fun defaults(value: Int = 0) {} }".utf8),
                provenance: provenance) != nil)
        }
        for (name, origin) in [("Authored", SourceOrigin.bundledStdlib), ("Residual", .residualStdlib), ("User", .user)] {
            _ = ctx.sourceManager.addFile(path: name + ".kt",
                contents: Data("package demo\nclass \(name) { fun defaults(value: Int = 0) {} }".utf8),
                origin: origin)
        }
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        var index = BundledDeclarationIndex.build(ast: ast, symbols: SymbolTable(), types: TypeSystem(),
            sourceManager: ctx.sourceManager, interner: ctx.interner, includeUserSources: true)
        let contextual = ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { ast.arena.decl($0) }
            .compactMap { declaration -> ClassDecl? in
                if case let .classDecl(value) = declaration { return value }
                return nil
            }.flatMap(\.memberFunctions).compactMap { ast.arena.decl($0) }
            .compactMap { declaration -> FunDecl? in
                if case let .funDecl(value) = declaration { return value }
                return nil
            }.first { ctx.interner.resolve($0.name) == "contextual" }
        #expect(contextual?.contextReceivers.count == 1)
        let plainIndex = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let owner = ["demo", "Imported"].map(ctx.interner.intern)
        let defaults = ctx.interner.intern("defaults")
        #expect(index.contains(ownerFQName: owner, name: defaults, arity: 3))
        for arity in 0...3 {
            #expect(index.containsImportedDefaultedMember(ownerFQName: owner, name: defaults, arity: arity)
                == (arity == 1 || arity == 2))
            #expect(index.contains(ownerFQName: owner, name: defaults, arity: arity) == (arity == 3))
            #expect(plainIndex.containsImportedDefaultedMember(ownerFQName: owner, name: defaults, arity: arity)
                == (arity == 1 || arity == 2))
        }
        #expect(index.containsImportedDefaultedMember(ownerFQName: owner, name: ctx.interner.intern("overloaded"), arity: 0))
        for (name, arity) in [("required", 0), ("interleaved", 1), ("varargs", 0), ("varargs", 1), ("extension", 0), ("generic", 0), ("property", 0)] {
            #expect(!index.containsImportedDefaultedMember(ownerFQName: owner, name: ctx.interner.intern(name), arity: arity))
        }
        for path in [["demo", "Imported", "Nested"], ["demo", "Imported", "Companion"], ["demo", "ClassOwner"], ["demo", "ObjectOwner"]] {
            #expect(index.containsImportedDefaultedMember(ownerFQName: path.map(ctx.interner.intern), name: defaults, arity: 0))
        }
        for name in ["protectedCall", "privateCall", "internalCall", "contextual"] {
            #expect(!index.containsImportedDefaultedMember(ownerFQName: ["demo", "ClassOwner"].map(ctx.interner.intern),
                name: ctx.interner.intern(name), arity: 0))
        }
        for name in ["Projection", "Plugin", "Platform", "Authored", "Residual", "User"] {
            #expect(!index.containsImportedDefaultedMember(ownerFQName: ["demo", name].map(ctx.interner.intern), name: defaults, arity: 0))
        }
        #expect(!index.containsImportedDefaultedMember(ownerFQName: ["demo"].map(ctx.interner.intern),
            name: ctx.interner.intern("topLevel"), arity: 0))
        index.insert(BundledMemberKey(ownerFQName: owner, name: defaults, arity: 4))
        index.insertImportedStdlibSymbols(keys: [])
        #expect(index.containsImportedDefaultedMember(ownerFQName: owner, name: defaults, arity: 2))
        #expect(index.contains(ownerFQName: owner, name: defaults, arity: 4))
    }

}
#endif

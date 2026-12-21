#if canImport(Testing)
import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CompilerPluginNoArgTests {

    private func runNoArg(
        source: String,
        className: String
    ) throws -> (sema: SemaModule, generated: Int) {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let classFQName = [interner.intern("com"), interner.intern("example"), interner.intern(className)]
        let classID = try #require(sema.symbols.lookup(fqName: classFQName))
        let initName = interner.intern("<init>")
        let unsigned = sema.symbols.define(
            kind: .constructor,
            name: initName,
            fqName: classFQName + [initName],
            declSite: nil,
            visibility: .public
        )
        sema.symbols.setParentSymbol(classID, for: unsigned)
        #expect(sema.symbols.functionSignature(for: unsigned) == nil)

        let context = CompilerPluginSemaContext(
            ast: ast,
            symbols: sema.symbols,
            types: sema.types,
            bindings: sema.bindings,
            diagnostics: ctx.diagnostics,
            interner: interner,
            pluginConfig: CompilerPluginConfig.parse(
                frontendFlags: ["plugin:org.jetbrains.kotlin.noarg:annotation=com.example.Entity"]
            ),
            sema: sema
        )
        let before = sema.pluginGeneratedConstructors.count
        NoArgPlugin().applyPostInheritanceSemaTransform(context)
        return (sema, sema.pluginGeneratedConstructors.count - before)
    }

    @Test
    func testConstructorWithoutSignatureDoesNotHideExistingZeroArgConstructor() throws {
        let result = try runNoArg(
            source: """
            package com.example

            annotation class Entity

            @Entity
            class Foo(val id: Int) {
                constructor() : this(0)
            }
            """,
            className: "Foo"
        )
        #expect(result.generated == 0)
    }

    @Test
    func testConstructorWithoutSignatureStillGetsPluginConstructor() throws {
        let result = try runNoArg(
            source: """
            package com.example

            annotation class Entity

            @Entity
            class Foo(val id: Int)
            """,
            className: "Foo"
        )
        #expect(result.generated == 1)
    }
}
#endif

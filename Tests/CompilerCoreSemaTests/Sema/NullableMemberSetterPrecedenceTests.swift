@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableMemberSetterPrecedenceTests {
    @Test
    func nullableExtensionSetterCanWinOverInapplicableMember() throws {
        let ctx = makeContextFromSource("""
        class Box(var mark: Int)
        var Box?.mark: String
            get() = "extension"
            set(value) {}
        fun direct(b: Box?) { b.mark = "extension" }
        fun safe(b: Box?) { b?.mark = 7 }
        fun member(b: Box) { b.mark = 8 }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ids = writes(ast: ast, interner: ctx.interner)
        #expect(ids.count == 3)
        let direct = try #require(ids.first)
        let setter = try #require(sema.bindings.callBinding(for: direct)?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: setter)?.parameterTypes == [sema.types.stringType])
        // Authored extension accessors use the declaration parent and forward
        // accessor registration, not the imported accessor metadata redirect.
        let owner = try #require(sema.symbols.parentSymbol(for: setter))
        let declaration = try #require(sema.symbols.symbol(owner))
        #expect(declaration.kind == .property)
        #expect(declaration.fqName.map(ctx.interner.resolve) == ["mark"])
        #expect(declaration.declSite != nil)
        #expect(!declaration.flags.contains(.importedLibrary))
        let box = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Box")]))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: box, args: [], nullability: .nullable)))
        #expect(sema.symbols.extensionPropertyReceiverType(for: owner) == receiver)
        #expect(sema.symbols.functionSignature(for: setter)?.receiverType == receiver)
        #expect(sema.symbols.extensionPropertySetterAccessor(for: owner) == setter)
        for id in ids.dropFirst() {
            #expect(sema.bindings.callBinding(for: id)?.chosenCallee != setter)
        }
    }

    @Test(arguments: [false, true])
    func nonNullOrUnimportedExtensionCannotMakeMemberWriteSafe(unimported: Bool) throws {
        let sources = unimported ? [
            """
            package hidden
            class Box(var mark: Int)
            var Box?.mark: String
                get() = "extension"
                set(value) {}
            """,
            """
            package consumer
            import hidden.Box
            fun bad(b: Box?) { b.mark = "extension" }
            """,
        ] : [
            """
            class Box(var mark: Int)
            var Box.mark: String
                get() = "extension"
                set(value) {}
            fun bad(b: Box?) { b.mark = "extension" }
            """,
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(writes(ast: ast, interner: ctx.interner).first)
        #expect(sema.bindings.callBinding(for: id) == nil)
    }

    @Test
    func nullableBoundCannotWriteNonnullMemberDirectly() throws {
        let ctx = makeContextFromSource("""
        open class Box(var mark: Int)
        fun <T: Box?> bad(b: T) { b.mark = 1 }
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func nullableBoundSelectsExtensionSetterButSafeAndNonnullControlsKeepMember() throws {
        let ctx = try semaContext(from: """
        open class Box(var mark: Int)
        var Box?.mark: String
            get() = "extension"
            set(value) {}
        fun <T: Box?> direct(b: T) { b.mark = "extension" }
        fun <T: Box?> safe(b: T) { b?.mark = 7 }
        fun <T: Box> member(b: T) { b.mark = 8 }
        fun <T: Box?> checked(b: T) { if (b != null) b.mark = 9 }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ids = writes(ast: ast, interner: ctx.interner)
        #expect(ids.count == 4)
        let direct = try #require(ids.first)
        let setter = try #require(sema.bindings.callBinding(for: direct)?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: setter)?.parameterTypes == [sema.types.stringType])
        // Authored extension accessors use the declaration parent and forward
        // accessor registration, not the imported accessor metadata redirect.
        let owner = try #require(sema.symbols.parentSymbol(for: setter))
        let declaration = try #require(sema.symbols.symbol(owner))
        #expect(declaration.kind == .property)
        #expect(declaration.fqName.map(ctx.interner.resolve) == ["mark"])
        #expect(declaration.declSite != nil)
        #expect(!declaration.flags.contains(.importedLibrary))
        let box = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Box")]))
        let receiver = sema.types.make(.classType(ClassType(classSymbol: box, args: [], nullability: .nullable)))
        #expect(sema.symbols.extensionPropertyReceiverType(for: owner) == receiver)
        #expect(sema.symbols.functionSignature(for: setter)?.receiverType == receiver)
        #expect(sema.symbols.extensionPropertySetterAccessor(for: owner) == setter)
        for id in ids.dropFirst() {
            #expect(sema.bindings.callBinding(for: id)?.chosenCallee != setter)
        }
    }

    private func writes(ast: ASTModule, interner: StringInterner) -> [ExprID] {
        ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberAssign(_, name, _, _), let .safeMemberAssign(_, name, _, _):
                return interner.resolve(name) == "mark" ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
    }
}

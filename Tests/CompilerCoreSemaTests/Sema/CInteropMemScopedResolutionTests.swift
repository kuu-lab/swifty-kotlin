@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CInteropMemScopedResolutionTests {
    private static let deferCalls = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        class Derived: DeferScope()
        fun install(scope: DeferScope, action: () -> Unit) = scope.defer(block = action)
        fun derived(scope: Derived, action: () -> Unit) = scope.defer(block = action)
        fun nested(action: () -> Unit): Int = memScoped {
            defer(block = action)
            42
        }
        class Other { fun defer(block: () -> Unit) { block() } }
        fun unrelated(scope: Other, action: () -> Unit) = scope.defer(block = action)
        """

    @Test(arguments: [false, true])
    func deferScopeKeepsBareAndSourceFinalMember(hasSource: Bool) throws {
        let ctx = try makeDeferContext(source: Self.deferCalls, hasSource: hasSource)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlinx", "cinterop", "DeferScope"].map(ctx.interner.intern)
        ))
        #expect(sema.symbols.isSourceBackedSymbol(owner) == hasSource)

        if !hasSource {
            let packageFQName = ["kotlinx", "cinterop"].map(ctx.interner.intern)
            let autofree = try #require(sema.symbols.lookupNominal(
                fqName: packageFQName + [ctx.interner.intern("AutofreeScope")]
            ))
            let placement = try #require(sema.symbols.lookupNominal(
                fqName: packageFQName + [ctx.interner.intern("NativePlacement")]
            ))
            #expect(sema.symbols.symbol(owner)?.flags.contains(.openType) == true)
            #expect(sema.symbols.symbol(autofree)?.flags.contains(.abstractType) == true)
            #expect(sema.symbols.directSupertypes(for: autofree).contains(owner))
            #expect(sema.symbols.directSupertypes(for: autofree).contains(placement))
            #expect(sema.types.isNominalSubtypeSymbol(autofree, of: placement))
            let autofreeType = try #require(sema.symbols.propertyType(for: autofree))
            #expect(sema.types.kind(of: autofreeType) == .classType(ClassType(
                classSymbol: autofree, args: [], nullability: .nonNull
            )))
        }
        try assertDeferBindings(in: ctx) { id in
            sema.symbols.isSourceBackedSymbol(id) == hasSource
                && sema.symbols.isSyntheticStubSymbol(id) != hasSource
        }
        let module = try #require(ctx.kir)
        let dump = module.dump(interner: ctx.interner, symbols: sema.symbols)
        let calls = dump.split(separator: "\n").filter {
            $0.contains("call kk_defer_scope_defer ") || $0.contains("virtualCall kk_defer_scope_defer ")
        }
        #expect(calls.count == 3)
        #expect(calls.allSatisfy { $0.contains("thrown=false") })
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func deferScopeKeepsOrdinaryImportedMember(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: Self.deferCalls)
        try assertDeferBindings(in: ctx) { id in mode.matchesOrigin(of: id, in: ctx) }
    }

    @Test(arguments: [false, true])
    func deferScopeRejectsPublicConstructionAndOverride(hasSource: Bool) throws {
        let ctx = try makeDeferContext(source: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.DeferScope
            fun direct(): DeferScope = DeferScope()
            class Invalid: DeferScope() { override fun defer(block: () -> Unit) { block() } }
            """, hasSource: hasSource)
        do { try runSema(ctx) } catch { /* inspect collected diagnostics */ }
        let codes = Set(ctx.diagnostics.diagnostics.map(\.code))
        #expect(codes.contains(hasSource ? "KSWIFTK-SEMA-0041" : "KSWIFTK-SEMA-0023"))
        #expect(codes.contains("KSWIFTK-SEMA-FINAL"))
    }

    private func makeDeferContext(source: String, hasSource: Bool) throws -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["defer-client.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "defer-client.kt", contents: Data(source.utf8))
        if hasSource {
            let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
            _ = ctx.sourceManager.addFile(path: "defer-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/kotlinx/cinterop/DeferScope.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "defer-scope.kt", contents: source, origin: .bundledStdlib)
        }
        return ctx
    }

    private func assertDeferBindings(in ctx: CompilationContext, matchesOrigin: (SymbolID) -> Bool) throws {
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let ownerFQName = pkg + [ctx.interner.intern("DeferScope")]
        let owner = try #require(symbols.lookupNominal(fqName: ownerFQName))
        let autofree = try #require(symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("AutofreeScope")]))
        #expect(sema.types.isNominalSubtypeSymbol(autofree, of: owner))
        let name = ctx.interner.intern("defer")
        let candidates = symbols.lookupAll(fqName: ownerFQName + [name])
        let member = try #require(candidates.count == 1 ? candidates.first : nil)
        #expect(matchesOrigin(member))
        #expect(symbols.parentSymbol(for: member) == owner)
        #expect(symbols.externalLinkName(for: member) == "kk_defer_scope_defer")
        let signature = try #require(symbols.functionSignature(for: member))
        #expect(signature.receiverType == sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        ))))
        #expect(signature.parameterTypes == [sema.types.make(.functionType(FunctionType(
            params: [], returnType: sema.types.unitType, isSuspend: false, nullability: .nonNull
        )))])
        #expect(signature.returnType == sema.types.unitType)
        #expect(!signature.canThrow)
        let parameter = try #require(signature.valueParameterSymbols.first.flatMap(symbols.symbol))
        #expect(parameter.name == ctx.interner.intern("block"))
        let chosen = sema.bindings.callBindings.compactMap { expr, binding in
            isUserSourceExpr(expr, in: ctx) && symbols.symbol(binding.chosenCallee)?.name == name
                ? binding.chosenCallee : nil
        }
        #expect(chosen.count == 4)
        #expect(chosen.contains(member))
        let linked = chosen.filter { symbols.externalLinkName(for: $0) == "kk_defer_scope_defer" }
        #expect(linked.count == 3)
        let unrelated = try #require(chosen.first { !linked.contains($0) })
        #expect(symbols.externalLinkName(for: unrelated) == nil && symbols.isSourceBackedSymbol(unrelated))
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("kotlinx.cinterop.DeferScope")
        })
    }

    @Test(arguments: ["direct", "alias", "wildcard", "qualified"])
    func resolvesTheDeclaredReceiverLambda(mode: String) throws {
        let (importLine, call) = switch mode {
        case "alias": ("import kotlinx.cinterop.memScoped as memoryScope", "memoryScope")
        case "wildcard": ("import kotlinx.cinterop.*", "memScoped")
        case "qualified": ("", "kotlinx.cinterop.memScoped")
        default: ("import kotlinx.cinterop.memScoped", "memScoped")
        }
        let ctx = try kirContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.MemScope
        \(importLine)

        fun scope(): Int = \(call)(block = {
            fun verifyReceiver(scope: MemScope): Int = 42
            verifyReceiver(this)
        })
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let memScoped = ["kotlinx", "cinterop", "memScoped"].map(ctx.interner.intern)
        let callID = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard let callee = sema.bindings.callBinding(for: $0)?.chosenCallee else { return false }
            return sema.symbols.symbol(callee)?.fqName == memScoped
        })
        #expect(sema.bindings.scopeFunctionKind(for: callID) == .scopeMemScoped)
        let binding = try #require(sema.bindings.callBinding(for: callID))
        #expect(binding.parameterMapping == [0: 0])
        #expect(binding.substitutedTypeArguments == [sema.types.intType])
        let module = try #require(ctx.kir)
        let instructions = try findKIRFunctionBody(named: "scope", in: module, interner: ctx.interner)
        #expect(instructions.contains {
            if case .beginFinallyGuard = $0 { return true }
            return false
        })
        #expect(instructions.contains {
            if case .endFinallyGuard = $0 { return true }
            return false
        })
        #expect(!instructions.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == binding.chosenCallee }
            return false
        })
    }

    @Test(arguments: ["wrong = { 1 }", "block = { 1 }, { 2 }"])
    func rejectsInvalidDeclaredArgumentShape(arguments: String) throws {
        _ = try semaContext(from: """
        import kotlinx.cinterop.memScoped

        fun bad(): Int = memScoped(\(arguments))
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func doesNotTreatSameSpellingAsAnIntrinsic() throws {
        let ctx = try kirContext(from: """
        private fun memScoped(work: () -> Int): Int = work()
        fun ordinary(): Int = memScoped(work = { 42 })
        """)
        let sema = try #require(ctx.sema)
        let callee = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("memScoped")]))
        let caller = try #require(sema.bindings.callBindings.first { $0.value.chosenCallee == callee })
        #expect(sema.bindings.scopeFunctionKind(for: caller.key) == nil)
    }

    @Test
    func explicitResultTypeConstrainsTheBlock() throws {
        let ctx = try kirContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun infer(): Int = memScoped<Int> {
            alloc<IntVar>()
            42
        }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ast.arena.exprs.indices.contains {
            sema.bindings.scopeFunctionKind(for: ExprID(rawValue: Int32($0))) == .scopeMemScoped
        })
        _ = try semaContext(from: """
        import kotlinx.cinterop.memScoped

        fun bad() = memScoped<String> { 42 }
        """, expecting: [.error(atLeast: true)])
    }

    private static let arenaConstructors = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*
        fun makeArena(): Arena = Arena()
        fun makeMemScope(): MemScope = MemScope()
        fun placement(scope: Arena): NativePlacement = scope
        fun memoryPlacement(scope: MemScope): NativePlacement = scope
        """

    @Test(arguments: [false, true], [false, true])
    func arenaConstructorsKeepIndependentSourceOrBareOwner(arenaSource: Bool, memScopeSource: Bool) throws {
        let ctx = try makeArenaConstructorContext(
            source: Self.arenaConstructors, arenaSource: arenaSource, memScopeSource: memScopeSource
        )
        try runToKIR(ctx)
        let sema = try #require(ctx.sema)
        try assertArenaConstructors(in: ctx) { id, name in
            let expected = name == "Arena" ? arenaSource : memScopeSource
            return sema.symbols.isSourceBackedSymbol(id) == expected
                && sema.symbols.isSyntheticStubSymbol(id) != expected
        }
        let module = try #require(ctx.kir)
        for (function, link) in [("makeArena", "kk_arena_new"), ("makeMemScope", "kk_memscope_new")] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.filter {
                guard case let .call(_, callee, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == link && arguments.isEmpty && !canThrow && thrown == nil
            }.count == 1)
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func arenaConstructorsKeepOrdinaryLinkedDeclaration(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: Self.arenaConstructors)
        try assertArenaConstructors(in: ctx) { id, _ in mode.matchesOrigin(of: id, in: ctx) }
    }

    @Test(arguments: [false, true])
    func arenaScopesRemainFinal(hasSource: Bool) throws {
        let ctx = try makeArenaConstructorContext(source: """
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.*
            class ArenaChild: Arena()
            class MemoryChild: MemScope()
            """, arenaSource: hasSource, memScopeSource: hasSource)
        do { try runSema(ctx) } catch { /* inspect collected diagnostics */ }
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-FINAL" }.count == 2)
    }

    private func makeArenaConstructorContext(
        source: String, arenaSource: Bool, memScopeSource: Bool
    ) throws -> CompilationContext {
        let ctx = makeCompilationContext(inputs: ["arena-client.kt"], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "arena-client.kt", contents: Data(source.utf8))
        if arenaSource || memScopeSource {
            let annotation = "package kotlin.internal; internal annotation class KsSymbolName(val name: String)"
            _ = ctx.sourceManager.addFile(path: "arena-annotation.kt", contents: Data(annotation.utf8), origin: .bundledStdlib)
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source: Data
            if arenaSource && memScopeSource {
                source = try Data(contentsOf: root.appendingPathComponent(
                    "Sources/CompilerCore/Stdlib/kotlinx/cinterop/ArenaScopes.kt"
                ))
            } else {
                let name = arenaSource ? "Arena" : "MemScope"
                let link = arenaSource ? "kk_arena_new" : "kk_memscope_new"
                source = Data("""
                    @file:OptIn(ExperimentalForeignApi::class)
                    package kotlinx.cinterop
                    public class \(name) @kotlin.internal.KsSymbolName("\(link)") constructor() : ArenaBase()
                    """.utf8)
            }
            _ = ctx.sourceManager.addFile(path: "arena-scopes.kt", contents: source, origin: .bundledStdlib)
        }
        return ctx
    }

    private func assertArenaConstructors(
        in ctx: CompilationContext, matchesOrigin: (SymbolID, String) -> Bool
    ) throws {
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let pkg = ["kotlinx", "cinterop"].map(ctx.interner.intern)
        let base = try #require(symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("ArenaBase")]))
        let placement = try #require(symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("NativePlacement")]))
        for (name, link) in [("Arena", "kk_arena_new"), ("MemScope", "kk_memscope_new")] {
            let fqn = pkg + [ctx.interner.intern(name)]
            let owner = try #require(symbols.lookupNominal(fqName: fqn))
            #expect(symbols.directSupertypes(for: owner).contains(base))
            #expect(sema.types.isNominalSubtypeSymbol(owner, of: placement))
            let candidates = symbols.lookupAll(fqName: fqn + [ctx.interner.intern("<init>")])
                .filter { symbols.symbol($0)?.kind == .constructor }
            let constructor = try #require(candidates.count == 1 ? candidates.first : nil)
            #expect(matchesOrigin(constructor, name))
            #expect(symbols.parentSymbol(for: constructor) == owner)
            #expect(symbols.symbol(constructor)?.visibility == .public)
            #expect(symbols.externalLinkName(for: constructor) == link)
            let signature = try #require(symbols.functionSignature(for: constructor))
            #expect(signature.returnType == sema.types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            ))))
            #expect(signature.parameterTypes.isEmpty)
            #expect(!signature.canThrow)
        }
    }

}

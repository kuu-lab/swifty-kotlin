@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineContextKeyOwnershipTests {
    private static let routes: [(target: TargetTriple, bundled: Bool)] = [
        (.hostDefault(), false), (.hostDefault(), true),
        (.wasmWASI, false), (.wasmWASI, true),
    ]

    @Test(arguments: StdlibProfile.allCases)
    func nestedKeyKeepsItsElementBoundInBundledAndBootstrapContexts(profile: StdlibProfile) throws {
        let input = """
        import kotlin.coroutines.CoroutineContext

        object UserKey : CoroutineContext.Key<UserElement>
        class UserElement : CoroutineContext.Element {
            override val key: CoroutineContext.Key<*> = UserKey
        }

        """
        let contextMembers = """
        fun find(context: CoroutineContext): UserElement? = context[UserKey]
        fun findExplicit(context: CoroutineContext): UserElement? = context.get(UserKey)
        fun remove(context: CoroutineContext): CoroutineContext = context.minusKey(UserKey)
        """
        for route in Self.routes {
            let ctx = try makeContext(
                route.bundled ? input + "\n" + contextMembers : input, profile: profile,
                target: route.target, bundled: route.bundled
            )
            let manager = ctx.sourceManager
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ownerName = ["kotlin", "coroutines", "CoroutineContext"].map(ctx.interner.intern)
            let keyName = ownerName + [ctx.interner.intern("Key")]
            let owner = try #require(sema.symbols.lookup(fqName: ownerName))
            let element = try #require(sema.symbols.lookup(fqName: ownerName + [ctx.interner.intern("Element")]))
            let keys = sema.symbols.lookupAll(fqName: keyName)
            try #require(keys.count == 1)
            let key = try #require(keys.first)
            #expect(sema.symbols.symbol(key)?.kind == .interface)
            #expect(sema.symbols.parentSymbol(for: key) == owner)
            let sourceFile = sema.symbols.sourceFileID(for: key)
            #expect((sourceFile.flatMap { manager.origin(of: $0) } == .bundledStdlib) == route.bundled)
            #expect(sema.bundledIndex.containsNominal(fqName: keyName) == route.bundled)
            #expect(sema.types.nominalTypeParameterVariances(for: key) == [.invariant])
            let parameters = sema.types.nominalTypeParameterSymbols(for: key)
            try #require(parameters.count == 1)
            let parameter = try #require(parameters.first)
            let bounds = sema.symbols.typeParameterUpperBounds(for: parameter)
            try #require(bounds.count == 1)
            let bound = try #require(bounds.first)
            guard case let .classType(elementBound) = sema.types.kind(of: bound) else {
                Issue.record("The key parameter must be bounded by CoroutineContext.Element")
                continue
            }
            #expect(elementBound.classSymbol == element)
            let syntheticParameter = keyName + ["$synthetic", "E"].map(ctx.interner.intern)
            #expect((sema.symbols.lookup(fqName: syntheticParameter) == nil) == route.bundled)
        }
    }
    @Test(arguments: StdlibProfile.allCases)
    func unrelatedKeyAndShadowedElementDoNotMatchTheContextKey(profile: StdlibProfile) throws {
        let source = """
        import kotlin.coroutines.CoroutineContext
        class Shadowed {
            interface Key<E>
            class Element
            val local: Key<Element>? = null
            fun wrongClassifier(key: Key<Element>): CoroutineContext.Key<*> = key
            fun wrongBound(key: CoroutineContext.Key<Element>) { constrained(key) }
        }
        fun <E : CoroutineContext.Element> constrained(key: CoroutineContext.Key<E>) {}
        """
        for route in Self.routes {
            let ctx = try makeContext(
                source, profile: profile, target: route.target, bundled: route.bundled,
                includeUnrelatedBundledKey: true
            )
            try runSema(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(Set(errors.map(\.code)) == ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-BOUND"])
            #expect(errors.allSatisfy { error in
                error.primaryRange.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .user
            })
            let sema = try #require(ctx.sema)
            let unrelated = ["Shadowed", "Key"].map(ctx.interner.intern)
            #expect(sema.symbols.lookup(fqName: unrelated) != nil)
            #expect(!sema.bundledIndex.containsNominal(fqName: unrelated))
            let otherLibraryKey = ["externalkeys", "OtherContext", "Key"].map(ctx.interner.intern)
            #expect(sema.bundledIndex.containsNominal(fqName: otherLibraryKey))
        }
    }

    private func makeContext(
        _ input: String, profile: StdlibProfile, target: TargetTriple, bundled: Bool,
        includeUnrelatedBundledKey: Bool = false
    ) throws -> CompilationContext {
        let userPath = "coroutine-key-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: userPath, contents: Data(input.utf8))
        if includeUnrelatedBundledKey {
            _ = manager.addFile(
                path: "__bundled_externalkeys/OtherContext.kt", contents: Data("""
                package externalkeys
                interface OtherContext {
                    interface Key<E>
                }
                """.utf8), origin: .bundledStdlib
            )
        }
        if bundled {
            let declarations = try BundledStdlib.collectBundledStdlibSources(
                profile: profile, forWasmTarget: target.isWasm
            )
            let library = try #require(declarations.first {
                $0.path == "__bundled_kotlin/coroutines/CoroutineContext.kt"
            })
            _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(
                moduleName: "CoroutineContextKeyOwnership", inputs: [userPath], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }

}

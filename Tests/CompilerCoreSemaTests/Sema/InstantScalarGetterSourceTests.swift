@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct InstantScalarGetterSourceTests {
    @Test(arguments: [false, true])
    func scalarGettersKeepTheirSourceTypesWithoutSyntheticBridgeRows(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import kotlin.time.*

            fun seconds(value: Instant): Long = value.epochSeconds
            fun nanos(value: Instant): Int = value.nanosecondsOfSecond
            """,
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let instant = try #require(ctx.symbol("kotlin.time.Instant"))
        let cases = [
            ("epochSeconds", "__kk_instant_epoch_seconds", "kk_instant_epoch_seconds", sema.types.longType),
            ("nanosecondsOfSecond", "__kk_instant_nano_of_second", "kk_instant_nano_of_second", sema.types.intType),
        ]
        for (propertyName, bridgeName, runtimeLink, scalarType) in cases {
            let property = try #require(ctx.symbol("kotlin.time.\(propertyName)"))
            #expect(sema.symbols.symbol(property)?.kind == .property)
            #expect(sema.symbols.propertyType(for: property) == scalarType)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let reads = memberCallExprIDs(named: propertyName, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(reads.count == 1)
            let read = try #require(reads.first)
            #expect(sema.bindings.extensionPropertyGetterCalls[read]?.chosenCallee == getter)
            #expect(ctx.symbol("kotlin.time.Instant.\(bridgeName)") == nil)
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && ($0.message.contains(bridgeName) || $0.message.contains(propertyName))
            })

            if useArtifact {
                // Imported property containers do not have a callable link;
                // the compiled accessor, rather than the container, does.
                #expect(sema.symbols.isImportedStdlibSymbol(property))
                let getterLink = try #require(sema.symbols.externalLinkName(for: getter))
                #expect(!getterLink.isEmpty)
                #expect(getterLink != runtimeLink)
                #expect(sema.symbols.functionSignature(for: getter)?.returnType == scalarType)
                continue
            }
            #expect(!sema.symbols.isSyntheticStubSymbol(property))
            let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
            #expect(declaration.visibility == .private)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
            #expect(sema.symbols.externalLinkName(for: declaration.id) == runtimeLink)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == scalarType)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                Issue.record("Expected Instant as the private bridge's extension receiver")
                continue
            }
            #expect(receiverType.classSymbol == instant)
        }
    }
}

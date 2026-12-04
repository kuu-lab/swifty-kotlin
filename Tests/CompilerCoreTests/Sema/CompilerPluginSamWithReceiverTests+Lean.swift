#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension CompilerPluginSamWithReceiverTests {
    @Test
    func testLeanSelectionPreservesTriggerAndInterfaceEligibility() {
        let triggers = ["com.example.Récepteur", "com.example.Other"]
        let receiver = "com.example.Re\u{301}cepteur"
        let candidates: [(kind: SymbolKind, flags: SymbolFlags, annotations: [String])] = [
            (.interface, [.funInterface], ["unrelated.Récepteur", receiver]),
            (.class, [.funInterface], [receiver]),
            (.interface, [], [receiver]),
            (.interface, [.funInterface, .synthetic], [receiver]),
            (.interface, [.funInterface, .precomputedStdlibSynthetic], [receiver]),
            (.interface, [.funInterface], ["unrelated.Récepteur"]),
            (.interface, [.funInterface], []),
            (.interface, [.funInterface, .importedLibrary], ["com.example.Other", receiver]),
        ]

        #expect(LeanParser.samWithReceiverSelection(triggers: nil, candidates: candidates) == [0, 5, 6, 7])
        #expect(LeanParser.samWithReceiverSelection(triggers: triggers, candidates: candidates) == [0, 7])
        #expect(LeanParser.samWithReceiverSelection(triggers: [], candidates: candidates) == [])
        #expect(LeanParser.samWithReceiverSelection(triggers: triggers, candidates: []) == [])
    }

    @Test
    func testSemaSelectsOnlyFunInterfacesWithConfiguredAnnotations() throws {
        let ctx = try semaContext(from: """
            package com.example

            annotation class First
            annotation class Second
            annotation class Unconfigured
            class Target

            @First fun interface Action { fun run(receiver: Target) }
            @Second fun interface OtherAction { fun run(receiver: Target) }
            @First interface Regular { fun run(receiver: Target) }
            @Second class AnnotatedClass
            @Unconfigured fun interface UnconfiguredAction { fun run(receiver: Target) }
            fun interface Plain { fun run(receiver: Target) }
            """,
            frontendFlags: [
                "plugin:org.jetbrains.kotlin.samWithReceiver:annotation=com.example.First",
                "plugin:org.jetbrains.kotlin.samWithReceiver:annotation=com.example.Second",
            ],
            includeStdlib: false
        )
        let selected = ctx.sema?.samWithReceiverInterfaces.compactMap { id in
            ctx.sema?.symbols.symbol(id).map { ctx.interner.resolve($0.name) }
        }
        #expect(selected?.sorted() == ["Action", "OtherAction"])
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension CompilerPluginSamWithReceiverTests {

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

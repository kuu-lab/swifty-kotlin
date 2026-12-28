@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ExtensionPropertySetterAssignmentTests {
    private let declarations = """
    var <T> T.receiverCallback: T.(String) -> String
        get() = { value: String -> value }
        set(value: T.(String) -> String) {}

    var Int.plainCallback: (String) -> String
        get() = { it }
        set(value) {}

    var Number.selectedCallback: (Boolean) -> Boolean
        get() = { it }
        set(value) {}
    var Int.selectedCallback: (String) -> String
        get() = { it }
        set(value) {}
    """

    private func context(_ source: String, inputs: [String] = ["/virtual/extension-property-setter.kt"]) -> CompilationContext {
        let ctx = makeCompilationContext(inputs: inputs, includeStdlib: false)
        for (path, text) in zip(inputs, source.components(separatedBy: "\n--- FILE ---\n")) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(text.utf8))
        }
        return ctx
    }

    @Test
    func receiverFunctionLambdasAndOverloadsAreContextualized() throws {
        let ctx = context(declarations + """

        fun valid() {
            1.receiverCallback = { "OK" }
            1.receiverCallback = { value: String -> value }
            1.plainCallback = { it }

            val typed: Int.(String) -> String = { value: String -> value }
            1.receiverCallback = typed

            var local: Int.(String) -> String = { value: String -> value }
            local = { value: String -> value }

            1.selectedCallback = { value: String -> value }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func setterValueTypeAndOverloadBoundaryRejectMismatchedLambdas() throws {
        let ctx = context(declarations + """

        fun invalid() {
            1.receiverCallback = { value: Int -> value.toString() }
            1.plainCallback = { 1 }
            1.selectedCallback = { value: Boolean -> value }
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Mismatched setter lambdas must be rejected")
    }

    @Test
    func privateExtensionSetterRemainsInaccessibleFromAnotherFile() throws {
        let paths = ["/virtual/private-extension-setter.kt", "/virtual/extension-setter-consumer.kt"]
        let ctx = context("""
        var Int.privateCallback: (String) -> String
            get() = { it }
            private set(value) {}
        --- FILE ---
        fun invalid() { 1.privateCallback = { value: String -> value } }
        """, inputs: paths)
        try runSema(ctx)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" },
            "A private extension setter must remain inaccessible across files: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func genericCallUsesExtensionSetterValueType() throws {
        let ctx = context("""
        class Box<T>
        fun <T> makeArray(): Array<T> = null as Array<T>
        var Int.items: Array<String>
            get() = makeArray()
            set(value) {}
        var String.items: Array<Int>
            get() = makeArray()
            set(value) {}
        var <T> Box<T>.items: Array<T>
            get() = makeArray()
            set(value) {}
        var <T> T.receiverItems: Array<T>
            get() = makeArray()
            set(value) {}
        var Number.selectedItems: Array<Int>
            get() = makeArray()
            set(value) {}
        var Int.selectedItems: Array<String>
            get() = makeArray()
            set(value) {}

        fun valid(box: Box<String>) {
            1.items = makeArray()
            "text".items = makeArray()
            box.items = makeArray()
            "text".receiverItems = makeArray()
            1.selectedItems = makeArray()
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contextualGenericCallDoesNotHideSetterAmbiguityOrTypeMismatch() throws {
        let ctx = context("""
        interface A
        interface B
        class Both : A, B
        fun <T> makeArray(): Array<T> = null as Array<T>
        var A.items: Array<String>
            get() = makeArray()
            set(value) {}
        var B.items: Array<String>
            get() = makeArray()
            set(value) {}
        fun ambiguous(receiver: Both) { receiver.items = makeArray() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" },
                "Expected an ambiguous setter: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func incompatibleExplicitGenericSetterValueIsRejected() throws {
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        var Int.names: Array<String>
            get() = makeArray()
            set(value) {}
        fun wrongType() { 1.names = makeArray<Int>() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An incompatible setter value must be rejected")
    }

    @Test
    func genericSetterValueDoesNotBypassPrivateSetter() throws {
        let paths = ["/virtual/private-extension-setter.kt", "/virtual/extension-setter-consumer.kt"]
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        var Int.privateNames: Array<String>
            get() = makeArray()
            private set(value) {}
        --- FILE ---
        fun invalid() { 1.privateNames = makeArray() }
        """, inputs: paths)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" },
                "A private extension setter must remain inaccessible: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inaccessibleSpecificSetterCannotFallBackToBroaderReceiver() throws {
        let paths = ["/virtual/private-specific-setter.kt", "/virtual/extension-setter-consumer.kt"]
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        var Number.names: Array<Int>
            get() = makeArray()
            set(value) {}
        var Int.names: Array<String>
            get() = makeArray()
            private set(value) {}
        --- FILE ---
        fun invalid() { 1.names = makeArray() }
        """, inputs: paths)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0040" },
                "An inaccessible specific setter must not fall back: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func memberExtensionSetterRequiresItsDispatchReceiver() throws {
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        class Owner {
            var Int.memberItems: Array<String>
                get() = makeArray()
                set(value) {}
        }
        fun invalid() { 1.memberItems = makeArray() }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "A member extension requires its enclosing receiver")
    }

    @Test
    func memberExtensionSetterUsesItsEnclosingReceiver() throws {
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        class Owner {
            var Int.memberItems: Array<String>
                get() = makeArray()
                set(value) {}
            fun valid() { 1.memberItems = makeArray() }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func importedObjectMemberExtensionSetterUsesItsObjectReceiver() throws {
        let ctx = context("""
        import Holder.items
        fun <T> makeArray(): Array<T> = null as Array<T>
        object Holder {
            var Int.items: Array<String>
                get() = makeArray()
                set(value) {}
        }
        fun valid() { 1.items = makeArray() }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericMemberExtensionSetterUsesDispatchReceiverTypeParameter() throws {
        let ctx = context("""
        fun <T> makeArray(): Array<T> = null as Array<T>
        class Owner<T> {
            var Int.items: Array<T>
                get() = makeArray()
                set(value) {}
            fun valid() { 1.items = makeArray() }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ExtensionAccessorReceiverLambdaTests {
    @Test(arguments: [
        "val B.authority: String get() = buildString { append(host); append(port.toString()) }",
        "fun B.authority(): String = buildString { append(host); append(port.toString()) }",
        "var B.authority: String get() = host; set(value) { buildString { append(host); append(value) } }",
        "val B.authority: String get() = buildString { buildString { append(host) } }",
        "val B.authority: String get() = buildString { append(this@authority.host) }"
    ])
    func accessorRetainsExtensionReceiver(declaration: String) throws {
        let ctx = makeContext("""
        class B(val host: String, val port: Int)
        class StringBuilder { fun append(value: String) {} }
        fun buildString(block: StringBuilder.() -> Unit): String {
            StringBuilder().block()
            return ""
        }
        \(declaration)
        """)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    // KUU-3914: an unqualified sibling extension property inside a
    // receiver-typed lambda binds to the enclosing extension receiver —
    // previously this was reported as KSWIFTK-SEMA-0022 unresolved reference
    // because extension-property lookup only considered the innermost
    // receiver-tower entry.
    @Test func siblingExtensionPropertyResolvesInsideReceiverLambda() throws {
        let ctx = makeContext("""
        class B(val host: String)
        class StringBuilder { fun append(value: String) {} }
        fun buildString(block: StringBuilder.() -> Unit): String {
            StringBuilder().block()
            return ""
        }
        val B.sibling: String get() = host
        val B.authority: String get() = buildString { append(sibling) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let sibling = try #require(sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("sibling")
        ]).first(where: { sema.symbols.symbol($0)?.kind == .property }))
        #expect(sema.bindings.identifierSymbols.values.contains(sibling))
    }

    // KUU-4340: an unqualified generic extension property inside an extension
    // function on the same receiver type binds through the implicit-receiver
    // tower — the property's own type parameter is instantiated from the
    // receiver (`Box<V>` supplies `T := V`), matching the explicit
    // `this.content` getter result. Previously this was reported as
    // KSWIFTK-SEMA-0022 unresolved reference.
    @Test func genericExtensionPropertyResolvesInsideExtensionFunction() throws {
        let path = "/virtual/extension-accessor-receiver-lambda.kt"
        let ctx = makeContext("""
        class Box<V>(val stored: V) { fun get(): V = stored }
        val <T> Box<T>.content: T get() = get()
        fun <V> Box<V>.readGeneric(): V = content
        fun Box<Int>.readConcrete(): Int = content
        class OtherReceiver
        fun <R> scoped(block: OtherReceiver.() -> R): R = OtherReceiver().block()
        fun Box<String>.readOuter(): String = scoped { content }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let contentName = ctx.interner.intern("content")
        let refs = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return name == contentName
        }
        #expect(refs.count == 3)
        let property = try #require(
            sema.symbols.lookupAll(fqName: [contentName])
                .first(where: { sema.symbols.symbol($0)?.kind == .property })
        )
        let readGeneric = try #require(
            ctx.symbol("readGeneric")
        )
        let receiverTypeParam = try #require(
            sema.symbols.functionSignature(for: readGeneric)?.typeParameterSymbols.first
        )
        for (index, ref) in refs.enumerated() {
            #expect(sema.bindings.identifierSymbols[ref] == property)
            #expect(sema.bindings.implicitReceiverMemberNames[ref] == contentName)
            let type = try #require(sema.bindings.exprType(for: ref))
            #expect(type != sema.types.errorType)
            if index == 0 {
                // The generic read keeps the function's own `V`: the
                // property's `T` was substituted from the `Box<V>` receiver.
                guard case let .typeParam(param) = sema.types.kind(of: type) else {
                    Issue.record("Expected a type parameter, got \(sema.types.kind(of: type))")
                    continue
                }
                #expect(param.symbol == receiverTypeParam)
            } else if index == 1 {
                #expect(type == sema.types.intType)
            } else {
                #expect(type == sema.types.stringType)
            }
        }
    }

    @Test func innerReceiverMemberKeepsPrecedence() throws {
        let ctx = makeContext("""
        class B(val host: String)
        class Scope(val host: Int)
        fun scoped(block: Scope.() -> Int): Int = Scope(42).block()
        val B.authority: Int get() = scoped { host }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let innerProperty = try #require(ctx.symbol("Scope.host"))
        #expect(sema.bindings.identifierSymbols.values.contains(innerProperty))
    }

    private func makeContext(_ source: String) -> CompilationContext {
        let path = "/virtual/extension-accessor-receiver-lambda.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

/// Receiver-parented top-level extensions and their KSP-443 aliases are lookup
/// entries, not dispatchable members. Counting either in `orderedOwnMethods`
/// inflates `vtableSize` and shifts `CharSequence.length`'s itable getter away
/// from the fixed slot the runtime registers for String objects
/// (`KSWIFTK-RUNTIME-0001`).
@Suite
struct ExtensionMemberAliasLayoutTests {
    /// Mirrors the KUU-545 trigger: an internal external extension declared on
    /// `CharSequence` that is never called, plus a `StringBuilder`-receiver
    /// control for the nominal-class case.
    private static let interfaceProbeLink = "__kk_kuu545_iface_probe"
    private static let classProbeLink = "__kk_kuu545_string_probe"
    private static let sourceExtensionName = "kuu545_source_extension_probe"
    private static let probeSource = """
    package kotlin.text

    import kotlin.internal.KsSymbolName

    internal fun CharSequence.\(sourceExtensionName)(): Int = 0

    @KsSymbolName("\(interfaceProbeLink)")
    internal external fun CharSequence.\(interfaceProbeLink)(): Int

    @KsSymbolName("\(classProbeLink)")
    internal external fun StringBuilder.\(classProbeLink)(): Int
    """

    private func compileWithBundledProbe() throws -> (sema: SemaModule, interner: StringInterner) {
        var result: (SemaModule, StringInterner)?
        try withTemporaryFile(contents: "fun noop() {}\n") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_kuu545_probe.kt",
                contents: Data(Self.probeSource.utf8),
                origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "bundled probe compilation should not emit errors: \(ctx.diagnostics.diagnostics)"
            )
            result = (try #require(ctx.sema), ctx.interner)
        }
        return try #require(result)
    }

    private func memberSlotNames(
        _ layout: NominalLayout,
        sema: SemaModule,
        interner: StringInterner
    ) -> [(name: String, slot: Int)] {
        layout.vtableSlots
            .map { symbolID, slot in
                (sema.symbols.symbol(symbolID).map { interner.resolve($0.name) } ?? "?", slot)
            }
            .sorted { $0.slot < $1.slot }
    }

    @Test
    func testInterfaceReceiverExternalExtensionAliasExcludedFromLayout() throws {
        let (sema, interner) = try compileWithBundledProbe()
        let charSequenceFQ = ["kotlin", "CharSequence"].map { interner.intern($0) }
        let charSequenceSymbol = try #require(sema.symbols.lookup(fqName: charSequenceFQ))
        let layout = try #require(sema.symbols.nominalLayout(for: charSequenceSymbol))

        // The alias exists under the receiver FQ name for owner+member lookup.
        let aliasFQ = charSequenceFQ + [interner.intern(Self.interfaceProbeLink)]
        let aliasSymbol = try #require(sema.symbols.lookupAll(fqName: aliasFQ).first)
        let aliasInfo = try #require(sema.symbols.symbol(aliasSymbol))
        #expect(aliasInfo.flags.contains(.extensionMemberAlias))
        #expect(sema.symbols.externalLinkName(for: aliasSymbol) == Self.interfaceProbeLink)

        // A source-backed top-level extension is also parented under its
        // receiver for lookup, but remains statically dispatched.
        let extensionFQ = ["kotlin", "text", Self.sourceExtensionName].map { interner.intern($0) }
        let sourceExtensionSymbol = try #require(sema.symbols.lookup(fqName: extensionFQ))
        #expect(sema.symbols.parentSymbol(for: sourceExtensionSymbol) == charSequenceSymbol)
        #expect(layout.vtableSlots[sourceExtensionSymbol] == nil)

        // Neither lookup entry owns a vtable slot: CharSequence's method space is exactly
        // get@0/subSequence@1, and the `length` property getter stays at
        // itable slot 2 — the contract runtimeRegisterCharSequenceItable
        // hardcodes for String objects.
        #expect(layout.vtableSize == 2)
        #expect(layout.vtableSlots[aliasSymbol] == nil)
        let slots = memberSlotNames(layout, sema: sema, interner: interner)
        #expect(slots.map(\.name) == ["get", "subSequence"])
        #expect(slots.map(\.slot) == [0, 1])

        let lengthSymbol = try #require(sema.symbols.lookup(
            fqName: charSequenceFQ + [interner.intern("length")]
        ))
        #expect(
            kirInterfacePropertyGetterSlot(
                interfaceProperty: lengthSymbol,
                interfaceSymbol: charSequenceSymbol,
                sema: sema,
                interner: interner
            ) == 2
        )
    }

    /// The same alias on a nominal *class* receiver must likewise stay out of
    /// the class's own-method slot space — extension aliases are statically
    /// dispatched and never need a vtable entry.
    @Test
    func testClassReceiverExternalExtensionAliasExcludedFromLayout() throws {
        let (sema, interner) = try compileWithBundledProbe()
        let stringBuilderFQ = ["kotlin", "text", "StringBuilder"].map { interner.intern($0) }
        let stringBuilderSymbol = try #require(sema.symbols.lookup(fqName: stringBuilderFQ))
        let layout = try #require(sema.symbols.nominalLayout(for: stringBuilderSymbol))

        let aliasFQ = stringBuilderFQ + [interner.intern(Self.classProbeLink)]
        let aliasSymbol = try #require(sema.symbols.lookupAll(fqName: aliasFQ).first)
        #expect(sema.symbols.symbol(aliasSymbol)?.flags.contains(.extensionMemberAlias) == true)
        #expect(layout.vtableSlots[aliasSymbol] == nil)
    }
}

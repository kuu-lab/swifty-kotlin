@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct WellKnownSymbolsTests {
    private static let fixture = SemaFixture(surface: "well-known symbols", includeStdlib: true)

    @Test
    func resolvesRepresentativeSymbolsByExactSymbolID() throws {
        let (sema, interner) = try Self.fixture.make(source: "fun noop() {}")

        let collectionCases: [([String], WellKnownCollectionFactory)] = [
            (["kotlin", "collections", "emptyList"], .emptyList),
            (["kotlin", "collections", "setOfNotNull"], .setOfNotNull),
            (["kotlin", "collections", "mapOf"], .mapOf),
        ]
        for (parts, expected) in collectionCases {
            let symbol = try #require(sema.symbols.lookup(fqName: parts.map(interner.intern)))
            #expect(sema.wellKnownSymbols.collectionFactory(for: symbol) == expected)
        }

        let enumCases: [([String], WellKnownEnumIntrinsic)] = [
            (["kotlin", "enumValues"], .enumValues),
            (["kotlin", "enumValueOf"], .enumValueOf),
            (["kotlin", "enums", "enumEntries"], .enumEntries),
            (["kotlin", "enums", "enumEntriesIntrinsic"], .enumEntriesIntrinsic),
        ]
        for (parts, expected) in enumCases {
            let symbol = try #require(sema.symbols.lookup(fqName: parts.map(interner.intern)))
            #expect(sema.wellKnownSymbols.enumIntrinsic(for: symbol) == expected)
        }

        let sourceBackedFactory = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("collections"),
            interner.intern("listOfNotNull"),
        ]))
        #expect(
            sema.wellKnownSymbols.collectionFactory(for: sourceBackedFactory) == nil,
            "Source-backed listOfNotNull must stay on its Kotlin implementation path"
        )
    }

    @Test
    func userDeclarationsWithWellKnownNamesShadowIntrinsicPaths() throws {
        let source = """
        fun emptyList(): String = "user list"
        fun enumValues(): String = "user enum"
        enum class Direction { NORTH, SOUTH }
        fun <T : Enum<T>> enumEntries(): String = "user entries"
        fun callEmptyList(): String = emptyList()
        fun callEnumValues(): String = enumValues()
        fun callEnumEntries(): String = enumEntries<Direction>()
        """
        let (sema, interner) = try Self.fixture.make(source: source)

        let userEmptyList = try #require(sema.symbols.lookup(fqName: [interner.intern("emptyList")]))
        let userEnumValues = try #require(sema.symbols.lookup(fqName: [interner.intern("enumValues")]))
        let userEnumEntries = try #require(sema.symbols.lookup(fqName: [interner.intern("enumEntries")]))
        #expect(sema.wellKnownSymbols.collectionFactory(for: userEmptyList) == nil)
        #expect(sema.wellKnownSymbols.enumIntrinsic(for: userEnumValues) == nil)
        #expect(sema.wellKnownSymbols.enumIntrinsic(for: userEnumEntries) == nil)
        #expect(
            sema.bindings.callBindings.values.contains { $0.chosenCallee == userEmptyList },
            "emptyList() should bind to the user declaration"
        )
        #expect(
            sema.bindings.callBindings.values.contains { $0.chosenCallee == userEnumValues },
            "enumValues() should bind to the user declaration"
        )
        #expect(
            sema.bindings.callBindings.values.contains { $0.chosenCallee == userEnumEntries },
            "enumEntries<Direction>() should bind to the user declaration when no explicit import is present"
        )
    }

    @Test
    func explicitImportOfEnumEntriesWinsOverSameNameUserDeclaration() throws {
        let source = """
        import kotlin.enums.enumEntries
        enum class Color { RED, GREEN, BLUE }
        fun <T : Enum<T>> enumEntries(): String = "USER_ENTRIES"
        fun useEntries() = enumEntries<Color>()
        """
        let (sema, interner) = try Self.fixture.make(source: source)

        let importedEnumEntries = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enums"), interner.intern("enumEntries"),
        ]))
        let userEnumEntries = try #require(sema.symbols.lookup(fqName: [interner.intern("enumEntries")]))
        let specialCall = try #require(sema.bindings.callBindings.first { id, binding in
            sema.bindings.stdlibSpecialCallKind(for: id) == .enumEntries
                && binding.chosenCallee == importedEnumEntries
        })
        #expect(specialCall.value.chosenCallee == importedEnumEntries)
        #expect(specialCall.value.chosenCallee != userEnumEntries)
    }

    @Test
    func importAliasesOfEnumIntrinsicsStayOnIntrinsicPath() throws {
        let source = """
        import kotlin.enumValueOf as evo
        import kotlin.enums.enumEntries as ee
        enum class Direction { NORTH, SOUTH }
        fun south(): Direction = evo<Direction>(name = "SOUTH")
        inline fun <reified T : Enum<T>> reifiedValue(name: String): T = evo<T>(name)
        fun entries() = ee<Direction>()
        """
        let (sema, interner) = try Self.fixture.make(source: source)

        let valueOfSymbol = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enumValueOf"),
        ]))
        let entriesSymbol = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enums"), interner.intern("enumEntries"),
        ]))
        let valueCalls = sema.bindings.callBindings.values.filter { $0.chosenCallee == valueOfSymbol }
        #expect(valueCalls.count == 2)
        #expect(valueCalls.allSatisfy {
            $0.parameterMapping == [0: 0] && $0.substitutedTypeArguments.count == 1
        })
        #expect(
            sema.bindings.callBindings.contains {
                sema.bindings.stdlibSpecialCallKind(for: $0.key) == .enumEntries
                    && $0.value.chosenCallee == entriesSymbol
            },
            "ee<Direction>() must take the enumEntries intrinsic path"
        )
    }

    @Test
    func wasmEnumIntrinsicsAllowConcreteButNotSymbolicTokens() throws {
        let builtin = "/virtual/EnumValueOf.kt"
        let entriesBuiltin = "/virtual/EnumEntries.kt"
        let input = "/virtual/wasm-enum-value.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: builtin, contents: Data("""
        package kotlin
        inline fun <reified T : Enum<T>> enumValueOf(name: String): T = null!!
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: entriesBuiltin, contents: Data("""
        package kotlin.enums
        inline fun <reified T : Enum<T>> enumEntries(): EnumEntries<T> = null!!
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: input, contents: Data("""
        import kotlin.enumValueOf as enumLookup
        import kotlin.enums.EnumEntries
        import kotlin.enums.enumEntries as entriesLookup
        enum class Color { RED, GREEN }
        fun concrete(): Color = enumLookup<Color>("GREEN")
        inline fun <reified T : Enum<T>> aliased(name: String): T = enumLookup<T>(name)
        inline fun <reified T : Enum<T>> qualified(name: String): T = kotlin.enumValueOf<T>(name)
        fun directEntries(): EnumEntries<Color> = entriesLookup<Color>()
        inline fun <reified T : Enum<T>> aliasedEntries(): EnumEntries<T> = entriesLookup<T>()
        inline fun <reified T : Enum<T>> qualifiedEntries(): EnumEntries<T> = kotlin.enums.enumEntries<T>()
        """.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(moduleName: "WasmEnumLookup", inputs: [builtin, entriesBuiltin, input],
                                     outputPath: "unused", emit: .kirDump, target: .wasmWASI,
                                     includeStdlib: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.message) == [
            "WebAssembly enum value lookup requires a concrete enum type argument.",
            "WebAssembly enum value lookup requires a concrete enum type argument.",
            "WebAssembly enum entries lookup requires a concrete enum type argument.",
            "WebAssembly enum entries lookup requires a concrete enum type argument.",
        ])
    }

    @Test
    func enumCollectionCallsKeepIntrinsicLoweringAfterResolution() throws {
        let source = """
        import kotlin.enumValues
        import kotlin.enumValues as allValues
        import kotlin.enums.EnumEntries
        import kotlin.enums.enumEntries
        import kotlin.enums.enumEntries as allEntries
        enum class Direction { NORTH, SOUTH }
        fun direct() = enumValues<Direction>()
        fun inferred(): Array<Direction> = enumValues()
        fun aliased() = allValues<Direction>()
        inline fun <reified T : Enum<T>> forwarded(): Array<T> = allValues<T>()
        fun values() = kotlin.enumValues<Direction>()
        fun entries() = kotlin.enums.enumEntries<Direction>()
        fun inferredEntries(): EnumEntries<Direction> = enumEntries()
        fun aliasedEntries(): EnumEntries<Direction> = allEntries<Direction>()
        inline fun <reified T : Enum<T>> forwardedEntries(): EnumEntries<T> = allEntries<T>()
        """
        let (sema, interner) = try Self.fixture.make(source: source)

        let valuesSymbol = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enumValues"),
        ]))
        let entriesSymbol = try #require(sema.symbols.lookup(fqName: [
            interner.intern("kotlin"), interner.intern("enums"), interner.intern("enumEntries"),
        ]))
        let valueCalls = sema.bindings.callBindings.filter {
            $0.value.chosenCallee == valuesSymbol
        }
        #expect(valueCalls.count == 5)
        #expect(valueCalls.allSatisfy {
            sema.bindings.stdlibSpecialCallKind(for: $0.key) == .enumValues
                && $0.value.substitutedTypeArguments.count == 1
        })
        let entriesCalls = sema.bindings.callBindings.filter { $0.value.chosenCallee == entriesSymbol }
        #expect(entriesCalls.count == 4)
        #expect(entriesCalls.allSatisfy {
            sema.bindings.stdlibSpecialCallKind(for: $0.key) == .enumEntries
                && $0.value.substitutedTypeArguments.count == 1
        })
    }
}

@Suite
struct KsSymbolNameSemaTests {

    // MARK: - Per-source diagnostic helpers

    @Test
    func testKsSymbolNameSema() throws {
        let userBridgeLink = "kk_user_bridge"
        let runtimeBridgeLink = "kk_runtime_bridge"
        let sources: [String] = [
            // interfaceBodylessFunctionDoesNotRequireBody
            """
            package sample0

                    interface Shape {
                        fun area(): Int
                    }

            """,
            // userKsSymbolNameAnnotationIsRejected
            """
            package sample1

                    import kotlin.internal.KsSymbolName

                    @KsSymbolName("\(userBridgeLink)")
                    fun userBridge(value: Int): Int = value

            """,
            // userExternalFunctionIsRejectedWithoutBodylessDiagnostic
            """
            package sample2

                    external fun userBridge(value: Int): Int

            """,
            // userKsSymbolNameExternalFunctionReportsReservedDiagnostics
            """
            package sample3

                    import kotlin.internal.KsSymbolName

                    @KsSymbolName(name = "\(userBridgeLink)")
                    external fun userBridge(value: Int): Int

            """,
            // nonExternalBodylessFunctionStillRequiresBody
            """
            package sample4

                    fun missingBody(): Int

            """,
            // bodylessKsSymbolNameInterfaceFunctionIsNotAbstract
            """
            package sample5

                    import kotlin.internal.KsSymbolName

                    interface RuntimeBridge {
                        @KsSymbolName("\(runtimeBridgeLink)")
                        fun bridge(): Int
                    }

                    class RuntimeBridgeImpl : RuntimeBridge

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            // === interfaceBodylessFunctionDoesNotRequireBody ===
            do {
                let sample0Diagnostics = diagnosticsForPath(paths[0], in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-0009", in: sample0Diagnostics)
            }

            // === userKsSymbolNameAnnotationIsRejected ===
            do {
                let sample1Diagnostics = diagnosticsForPath(paths[1], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0007", in: sample1Diagnostics)
            }

            // === userExternalFunctionIsRejectedWithoutBodylessDiagnostic ===
            do {
                let sample2Diagnostics = diagnosticsForPath(paths[2], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0008", in: sample2Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-0009", in: sample2Diagnostics)
            }

            // === userKsSymbolNameExternalFunctionReportsReservedDiagnostics ===
            do {
                let sample3Diagnostics = diagnosticsForPath(paths[3], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0007", in: sample3Diagnostics)
                assertHasDiagnostic("KSWIFTK-SEMA-0008", in: sample3Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-0009", in: sample3Diagnostics)
            }

            // === nonExternalBodylessFunctionStillRequiresBody ===
            do {
                let sample4Diagnostics = diagnosticsForPath(paths[4], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0009", in: sample4Diagnostics)
            }

            // === bodylessKsSymbolNameInterfaceFunctionIsNotAbstract ===
            do {
                let sample5Diagnostics = diagnosticsForPath(paths[5], in: ctx)
                assertHasDiagnostic("KSWIFTK-SEMA-0007", in: sample5Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-ABSTRACT", in: sample5Diagnostics)

                let sema = try #require(ctx.sema)
                let bridge = try #require(ctx.symbol("sample5.RuntimeBridge.bridge"))
                #expect(!sema.symbols.symbol(bridge)!.flags.contains(.abstractType))
                #expect(sema.symbols.externalLinkName(for: bridge) == runtimeBridgeLink)
            }
        }
    }

    @Test
    func bundledKsSymbolNameCanBindToProperty() throws {
        let ctx = try semaContext(from: "fun read(pair: Pair<Int, String>): Int = pair.first\n", includeStdlib: true)

        let sema = try #require(ctx.sema)
        let pairFQName = ["kotlin", "Pair"].map(ctx.interner.intern)
        let pairSymbol = try #require(sema.symbols.lookup(fqName: pairFQName))
        let firstSymbol = try #require(
            sema.symbols.lookup(fqName: pairFQName + [ctx.interner.intern("first")])
        )

        #expect(sema.symbols.symbol(firstSymbol)?.kind == .property)
        #expect(sema.symbols.parentSymbol(for: firstSymbol) == pairSymbol)
        #expect(sema.symbols.externalLinkName(for: firstSymbol) == runtimeABIName(.pairFirst))
        #expect(
            sema.symbols.annotations(for: firstSymbol).contains {
                KnownCompilerAnnotation.ksSymbolName.matches($0.annotationFQName)
            }
        )
    }
}

private final class CapturedCompilerNameIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[InternedString]] = []

    func append(_ ids: [InternedString]) {
        lock.lock()
        defer { lock.unlock() }
        values.append(ids)
    }

    func snapshot() -> [[InternedString]] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Suite
struct KnownCompilerNamesCacheTests {
    @Test func preservesExistingIDsAndRegistrationOrder() {
        let interner = StringInterner()
        #expect(interner.snapshotValues().isEmpty)
        let userName = interner.intern("userName")
        let existingList = interner.intern("List")
        let initialNames = interner.snapshotValues()

        let first = KnownCompilerNames(interner: interner)
        let registeredNames = interner.snapshotValues()
        let laterName = interner.intern("laterName")
        let second = KnownCompilerNames(interner: interner)

        #expect(first.list == existingList)
        #expect(second.list == existingList)
        #expect(first.kotlinCollectionsListFQName == second.kotlinCollectionsListFQName)
        #expect(first.atomicScalarFactoryFQNames == second.atomicScalarFactoryFQNames)
        #expect(registeredNames[Int(userName.rawValue)] == initialNames[Int(userName.rawValue)])
        #expect(Int(laterName.rawValue) == registeredNames.count)
        #expect(interner.snapshotValues() == registeredNames + ["laterName"])
    }

    @Test func keepsIndependentInternerIDsSeparate() {
        let firstInterner = StringInterner()
        firstInterner.preload(["kotlin", "collections", "List"])
        let secondInterner = StringInterner()
        secondInterner.preload(["unrelated"])

        let first = KnownCompilerNames(interner: firstInterner)
        let second = KnownCompilerNames(interner: secondInterner)
        let firstAgain = KnownCompilerNames(interner: firstInterner)

        #expect(first.list != second.list)
        #expect(firstAgain.list == first.list)
        #expect(first.kotlinCollectionsListFQName.map(firstInterner.resolve) == ["kotlin", "collections", "List"])
        #expect(second.kotlinCollectionsListFQName.map(secondInterner.resolve) == ["kotlin", "collections", "List"])
        #expect(firstAgain.atomicScalarFactoryFQNames == first.atomicScalarFactoryFQNames)
    }

    @Test func concurrentFirstAccessCoexistsWithInterning() throws {
        let interner = StringInterner()
        let group = DispatchGroup()
        let captured = CapturedCompilerNameIDs()

        for index in 0 ..< 16 {
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                let custom = interner.intern("custom_\(index)")
                let names = KnownCompilerNames(interner: interner)
                captured.append([names.byte, names.main] + names.kotlinCollectionsListFQName + [custom])
            }
        }

        try #require(group.wait(timeout: .now() + .seconds(60)) == .success)
        let results = captured.snapshot()
        #expect(results.count == 16)
        for ids in results {
            #expect(ids.prefix(5).map(interner.resolve) == ["Byte", "main", "kotlin", "collections", "List"])
        }
        #expect(Set(results.compactMap(\.last).map(interner.resolve)) == Set((0 ..< 16).map { "custom_\($0)" }))
    }
}

@Suite
struct SyntheticSymbolSchemeTests {
    /// Last original in the persisted positive-symbol encoding.
    private static let lastEncodableOriginal: Int32 = 11_221_110

    @Test
    func leanMigrationRoundTripsBoundaryAndMirrorBands() {
        let firstProperty = SymbolID(rawValue: 0)
        #expect(SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: firstProperty).rawValue == -10_001)
        #expect(SyntheticSymbolScheme.propertySetterAccessorSymbol(for: firstProperty).rawValue == -10_002)

        let lastProperty = SymbolID(rawValue: Self.lastEncodableOriginal)
        let lastGetter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: lastProperty)
        #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(lastGetter) == lastProperty)

        let mirrorOriginal = SymbolID(rawValue: -1_000_000)
        let mirrorReceiver = SyntheticSymbolScheme.receiverParameterSymbol(for: mirrorOriginal)
        #expect(mirrorReceiver.rawValue == -1_009_000_000)
        #expect(SyntheticSymbolScheme.receiverParameterOwner(for: mirrorReceiver) == mirrorOriginal)

        for accessorOriginal in [SymbolID(rawValue: 110_000), lastProperty] {
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: accessorOriginal)
            let receiver = SyntheticSymbolScheme.receiverParameterSymbol(for: getter)
            #expect(SyntheticSymbolScheme.receiverParameterOwner(for: receiver) == getter)
        }
    }

    /// Real symbols, `.invalid`, the exclusive end of the first band, and the
    /// accessor-receiver band are not getter accessors.
    @Test
    func leanMigrationRejectsReservedAndOutsideBands() {
        for raw in [Int32(0), 1, -1, -1_000_000, -900_000_000] {
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(SymbolID(rawValue: raw)) == nil)
        }
    }

    /// `propertyOwnerOfGetterAccessor` inverts the getter encoding and rejects
    /// every other synthetic kind and every real symbol.
    @Test
    func propertyOwnerOfGetterAccessorRoundTripsOnlyGetters() {
        for raw in [Int32(0), 1, 7, 4999, 100_000, 109_999, 110_000, 110_990] {
            let property = SymbolID(rawValue: raw)
            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(getter) == property)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(setter) == nil)
            #expect(SyntheticSymbolScheme.propertyOwnerOfGetterAccessor(property) == nil)
        }
    }

    /// All synthetic kinds derived from the same original symbol must be
    /// distinct, and a setter accessor must round-trip back to its property.
    @Test
    func syntheticKindsAreMutuallyDistinctAndSetterRoundTrips() {
        for raw in [Int32(1), 90, 8251, 9251] {
            let symbol = SymbolID(rawValue: raw)
            let derived = [
                SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol),
                SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol),
                SyntheticSymbolScheme.receiverParameterSymbol(for: symbol),
                SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: symbol),
                SyntheticSymbolScheme.defaultMaskSymbol(for: symbol),
                SyntheticSymbolScheme.defaultStubSymbol(for: symbol),
            ]
            #expect(Set(derived).count == derived.count)

            let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: symbol)
            #expect(SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(setter))
            #expect(SyntheticSymbolScheme.originalPropertySymbolFromSetterAccessor(setter) == symbol)

            let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: symbol)
            #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(getter))
            #expect(!SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(getter))
        }
    }

    /// Symbols derived from the largest encodable original must still decode as
    /// accessors: leaving the band aliases the synthetic type-parameter and
    /// lambda-parameter families, which reintroduces the wrong-callee
    /// miscompile the interleaved layout was introduced to remove.
    @Test
    func bandStaysCollisionFreeAtItsCapacityLimit() {
        let last = SymbolID(rawValue: Self.lastEncodableOriginal)
        let setter = SyntheticSymbolScheme.propertySetterAccessorSymbol(for: last)
        let getter = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: last)

        #expect(SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(setter))
        #expect(SyntheticSymbolScheme.originalPropertySymbolFromSetterAccessor(setter) == last)
        #expect(SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(getter))
        #expect(!SyntheticSymbolScheme.isLikelySyntheticSetterAccessor(getter))
    }

    /// A reified type token is derived from a metadata type-parameter symbol,
    /// which is itself negative. Such originals must stay in the negative
    /// symbol space instead of wrapping into the positive range, where they
    /// would alias a real symbol.
    @Test
    func syntheticOriginalsStayInTheNegativeSymbolSpace() {
        var seen: Set<SymbolID> = []
        for index in Int32(0)...2000 {
            // Mirrors HeaderHelpers.syntheticTypeParameterBase - index.
            let typeParameter = SymbolID(rawValue: -1_000_000 - index)
            let token = SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: typeParameter)

            #expect(token.rawValue < 0)
            #expect(!SyntheticSymbolScheme.isLikelySyntheticPropertyAccessor(token))
            #expect(seen.insert(token).inserted, "token(\(typeParameter.rawValue)) aliases another token")

            // Real-symbol tokens must not land on synthetic-symbol tokens.
            #expect(SyntheticSymbolScheme.reifiedTypeTokenSymbol(for: SymbolID(rawValue: index)) != token)
        }
    }
}

@testable import CompilerCore
import RuntimeABI
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct RuntimeABIExternalLinkValidationTests {
    @Test func testPlatformForeignLinksAreNotRuntimeBridges() {
        #expect(!requiresRuntimeABISpec("pthread_self", isPlatformDeclaration: true))
        #expect(!requiresRuntimeABISpec("clock_gettime", isPlatformDeclaration: true))
        #expect(requiresRuntimeABISpec("kk_missing_bridge", isPlatformDeclaration: true))
        #expect(requiresRuntimeABISpec("__kk_missing_bridge", isPlatformDeclaration: true))
        #expect(requiresRuntimeABISpec("missing_bridge", isPlatformDeclaration: false))
    }

    @Test func testObjectBridgeIsAZeroArgumentHandleGetter() {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        class Element {
            @KsSymbolName("get_key")
            companion object Key : Context.Key<Element>
            @KsSymbolName("get_name")
            val name: String
        }
        """, relativePath: "element.kt")
        #expect(declarations.map(\.linkName) == ["get_key", "get_name"])
        let key = declarations[0]
        #expect(!key.hasReceiver)
        #expect(!key.isInObjectScope)
        #expect(expectedRuntimeABIParameterTypes(for: key).isEmpty)
        #expect(expectedRuntimeABIReturnType(for: key) == RuntimeABICType.intptr.rawValue)
        #expect(declarations[1].hasReceiver)
    }

    @Test func testPropertyBridgeAnnotationDoesNotLeakToFollowingFunction() throws {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        interface Contract {
            @KsSymbolName("get_context")

            val context: Context
            @KsSymbolName("resume_with")
            fun resumeWith(result: Result<Int>)
        }
        @KsSymbolName("get_length") val String.length: Int
        """, relativePath: "contract.kt")
        #expect(declarations.map(\.linkName) == ["get_context", "resume_with", "get_length"])
        #expect(declarations.map(\.arity) == [0, 1, 0])
        #expect(declarations.allSatisfy { $0.hasReceiver })
        #expect(declarations.first?.returnType == "Context")
        #expect(declarations.last?.receiverType == "String")
    }

    @Test func testGenericExtensionPropertyBridgePreservesReceiverAndResultType() throws {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        @KsSymbolName("unbounded") val <T> T.value: T
        @KsSymbolName("bounded") external val <T : CVariable> T.ptr: CPointer<T>
        @KsSymbolName("nested") val <T : Container<List<Int>>, U : (T) -> String> T.nested: Pair<T, U>
        @KsSymbolName("qualified") val <T : kotlin.Any> T.value: T
        @KsSymbolName("plain") val String.length: Int
        @KsSymbolName("top") val count: Int
        """, relativePath: "genericProperties.kt")
        #expect(declarations.map(\.linkName) == ["unbounded", "bounded", "nested", "qualified", "plain", "top"])
        #expect(declarations.map(\.receiverType) == ["T", "T", "T", "T", "String", nil])
        #expect(declarations.map(\.returnType) == ["T", "CPointer<T>", "Pair<T, U>", "T", "Int", "Int"])
        #expect(declarations.map(\.arity) == [0, 0, 0, 0, 0, 0])
        #expect(declarations.map(\.hasReceiver) == [true, true, true, true, true, false])
        #expect(propertyFunctionHeader(in: "val <T : Container<List<Int>> T.ptr: CPointer<T>") == nil)
        #expect(propertyFunctionHeader(in: "val <T : CVariable> ptr: CPointer<T>") == nil)
        #expect(propertyFunctionHeader(in: "val <T : CVariable> T.ptr") == nil)

        let actual = try #require(collectBundledKsSymbolNameDeclarations().first { $0.linkName == "kk_cvar_ptr" })
        #expect(actual.relativePath == "kotlinx/cinterop/VariablePointer.kt")
        #expect(actual.receiverType == "T")
        #expect(actual.returnType == "CPointer<T>")
        #expect(actual.arity == 0)
        #expect(actual.hasReceiver)
        let spec = try #require(RuntimeABISpec.byName[actual.linkName])
        #expect(spec.parameters.map(\.type) == [.intptr])
        #expect(runtimeABIArityCandidates(for: actual, specs: [spec]) == [0, 1])
        #expect(expectedRuntimeABIParameterTypeVariants(for: actual) == [[RuntimeABICType.intptr.rawValue]])
    }

    @Test func testRegisteredSemaExternalLinkNamesExistInRuntimeABI() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        let sema = try #require(ctx.sema)
        let runtimeABINames = Set(RuntimeABISpec.allFunctions.map(\.name))
        let platform = ctx.interner.intern("platform")
        let linkNames = Set(sema.symbols.allSymbols().compactMap { symbol -> String? in
            guard let name = sema.symbols.externalLinkName(for: symbol.id),
                  requiresRuntimeABISpec(name, isPlatformDeclaration: symbol.fqName.first == platform)
            else { return nil }
            return name
        }.filter { !$0.isEmpty })
        let runtimeBridgeLinkNames = Set(linkNames.filter { isRuntimeABIBridgeLinkName($0) })
        let directCInteropLinkNames = linkNames.subtracting(runtimeBridgeLinkNames)
        let missing = runtimeBridgeLinkNames
            .subtracting(runtimeABINames)
            .subtracting(allowedCompilerExternalLinks)
            .sorted()
        let unpinnedDirectCInteropLinkNames = directCInteropLinkNames
            .subtracting(pinnedNativeCInteropLinkNames)
            .sorted()

        #expect(
            missing.isEmpty,
            Comment(rawValue: "Runtime bridge externalLinkName values missing from RuntimeABISpec: \(missing.joined(separator: ", "))")
        )
        #expect(
            unpinnedDirectCInteropLinkNames.isEmpty,
            Comment(rawValue: "Direct C interop externalLinkName values missing from pinned native C interop signatures: \(unpinnedDirectCInteropLinkNames.joined(separator: ", "))")
        )
    }

    @Test func testBareLegacyNumericAtomicCASMatchesPhysicalRuntimeABI() throws {
        let ctx = try loweringContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.AtomicInt as LegacyInt
            import kotlin.concurrent.AtomicLong as LegacyLong
            import kotlin.concurrent.atomics.AtomicInt
            import kotlin.concurrent.atomics.AtomicLong
            fun legacyInt(a: LegacyInt, before: Int, after: Int): Boolean =
                a.compareAndSet(expect = before, update = after)
            fun legacyLong(a: LegacyLong, before: Long, after: Long): Boolean =
                a.compareAndSet(expect = before, update = after)
            fun canonicalInt(a: AtomicInt, before: Int, after: Int): Boolean =
                a.compareAndSet(expect = before, update = after)
            fun canonicalLong(a: AtomicLong, before: Long, after: Long): Boolean =
                a.compareAndSet(expect = before, update = after)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (kind, type, link) in [
            ("Int", sema.types.intType, "kk_atomic_int_compareAndSet"),
            ("Long", sema.types.longType, "kk_atomic_long_compareAndSet"),
        ] {
            let spec = try #require(RuntimeABISpec.byName[link])
            #expect(!spec.isThrowing)
            #expect(spec.parameters.map(\.type) == Array(repeating: RuntimeABICType.intptr, count: 3))
            #expect(spec.returnType == .intptr)
            #expect(RuntimeABISpec.nonThrowingRuntimeCalleeNames.contains(link))
            for (package, function) in [
                (["kotlin", "concurrent"], "legacy" + kind),
                (["kotlin", "concurrent", "atomics"], "canonical" + kind),
            ] {
                let fqName = (package + ["Atomic" + kind, "compareAndSet"]).map(ctx.interner.intern)
                let members = sema.symbols.lookupAll(fqName: fqName).filter {
                    sema.symbols.symbol($0)?.kind == .function
                }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.isSyntheticStubSymbol(member))
                #expect(sema.symbols.externalLinkName(for: member) == link)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.parameterTypes == [type, type])
                #expect(signature.returnType == sema.types.booleanType)
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["expect", "update"])
                let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
                let calls = body.filter {
                    guard case let .call(symbol, callee, args, _, canThrow, thrownResult, _, _) = $0,
                        (symbol == member || ctx.interner.resolve(callee) == link)
                    else { return false }
                    #expect(ctx.interner.resolve(callee) == link)
                    #expect(args.count == 3)
                    #expect(!canThrow)
                    #expect(thrownResult == nil)
                    return true
                }
                #expect(calls.count == 1)
            }
        }
    }

    @Test func testExternalReifiedRuntimeBridgeCountsOnlyExplicitTypeWitnesses() throws {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        @KsSymbolName("kk_reified_test")
        external inline fun <reified T : Container<List<Int>>, U, reified V : (T) -> U> f(value: Int): T
        @KsSymbolName("kk_plain_test")
        external fun <T> f(value: T): T
        @KsSymbolName("kk_nonexternal_test")
        inline fun <reified T> f(value: T): T
        @KsSymbolName("kk_fn_source_test")
        external inline fun <reified T> f(value: T): T
        @KsSymbolName("foreign_test")
        external inline fun <reified T> f(value: T): T
        @KsSymbolName("kk_qualified_test")
        external inline fun <reified T : kotlin.Any> f(): T
        @KsSymbolName("kk_malformed_test")
        external inline fun <reified T : List<Int> f(): Int
        """, relativePath: "reified.kt")
        #expect(declarations.map(\.linkName) == ["kk_reified_test", "kk_plain_test", "kk_nonexternal_test", "kk_fn_source_test", "foreign_test", "kk_qualified_test", "kk_malformed_test"])
        #expect(declarations.map { runtimeABIArityCandidates(for: $0, specs: []) } == [[3], [1], [1], [1], [1], [1], [0]])
        let reified = try #require(declarations.first)
        #expect(reified.arity == 1)
        #expect(runtimeABIArityCandidates(for: reified, specs: []) == [3])
        #expect(expectedRuntimeABIParameterTypes(for: reified) == Array(repeating: RuntimeABICType.intptr.rawValue, count: 3))

        for (link, count) in [("kk_cinterop_alignof", 1), ("kk_cinterop_sizeof", 1), ("kk_interpret_cpointer", 2)] {
            let declaration = try #require(collectBundledKsSymbolNameDeclarations().first { $0.linkName == link })
            let spec = try #require(RuntimeABISpec.byName[link])
            #expect(runtimeABIArityCandidates(for: declaration, specs: [spec]) == [count])
            #expect(expectedRuntimeABIParameterTypeVariants(for: declaration) == [Array(repeating: RuntimeABICType.intptr.rawValue, count: count)])
            #expect(spec.parameters.map(\.type) == Array(repeating: RuntimeABICType.intptr, count: count))
        }
    }

    @Test(arguments: ["suspend () -> T", "suspend CoroutineScope.() -> T"])
    func testTimeoutLauncherUsesPackedChildContinuationABI(blockType: String) throws {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        @KsSymbolName("\(runtimeABIName(.withTimeout))")
        external suspend fun <T> withTimeout(timeMillis: Long, block: \(blockType)): T
        @KsSymbolName("\(runtimeABIName(.withTimeoutOrNull))")
        external suspend fun <T> withTimeoutOrNull(timeMillis: Long, block: \(blockType)): T?
        @KsSymbolName("\(runtimeABIName(.withTimeoutOrNullThrowing))")
        external suspend fun <T> withTimeoutOrNull(timeMillis: Long, block: \(blockType)): T?
        """, relativePath: "timeout.kt")
        #expect(declarations.count == 3)
        let expectedByLinkName: [String: (isThrowing: Bool, expectedParameterTypes: [String], expectedArityCandidates: Set<Int>)] = [
            runtimeABIName(.withTimeout): (
                isThrowing: true,
                expectedParameterTypes: [
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.nullableIntptrPointer.rawValue,
                ],
                expectedArityCandidates: [2, 4]
            ),
            runtimeABIName(.withTimeoutOrNull): (
                isThrowing: false,
                expectedParameterTypes: [
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                ],
                expectedArityCandidates: [2, 3]
            ),
            runtimeABIName(.withTimeoutOrNullThrowing): (
                isThrowing: true,
                expectedParameterTypes: [
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.intptr.rawValue,
                    RuntimeABICType.nullableIntptrPointer.rawValue,
                ],
                expectedArityCandidates: [2, 4]
            ),
        ]
        let baseValueParameterTypes = Array(repeating: RuntimeABICType.intptr.rawValue, count: 3)
        for declaration in declarations {
            #expect(declaration.arity == 2)
            #expect(declaration.isSuspend)
            #expect(!declaration.hasReceiver)
            #expect(declaration.valueParameterTypes == ["Long", blockType])
            let specs = RuntimeABISpec.allFunctions.filter { $0.name == declaration.linkName }
            #expect(specs.count == 1)
            let spec = try #require(specs.first)
            let expected = try #require(expectedByLinkName[declaration.linkName])
            #expect(spec.isThrowing == expected.isThrowing)
            #expect(spec.parameterTypeStrings == expected.expectedParameterTypes)
            // The block entry point and packed continuation occupy one slot each;
            // only throwing bridges append an outThrown slot (KUU-1218).
            #expect(runtimeABIArityCandidates(for: declaration, specs: specs) == expected.expectedArityCandidates)
            #expect(expectedRuntimeABIParameterTypeVariants(for: declaration) == [
                baseValueParameterTypes,
            ])
        }
    }

    @Test func testSuspendBottomRuntimeBridgeReturnsPhysicalWord() throws {
        let declarations = bundledKsSymbolNameDeclarations(in: """
        @KsSymbolName("kk_suspend_bottom")
        external suspend fun park(): Nothing
        @KsSymbolName("kk_bottom")
        external fun fail(): Nothing
        @KsSymbolName("kk_nonexternal_bottom")
        suspend fun localPark(): Nothing
        @KsSymbolName("kk_fn_source_bottom")
        external suspend fun sourcePark(): Nothing
        @KsSymbolName("foreign_bottom")
        external suspend fun foreignPark(): Nothing
        @KsSymbolName("kk_suspend_unit")
        external suspend fun wait(): Unit
        """, relativePath: "suspendBottom.kt")
        #expect(declarations.map(\.linkName) == ["kk_suspend_bottom", "kk_bottom", "kk_nonexternal_bottom", "kk_fn_source_bottom", "foreign_bottom", "kk_suspend_unit"])
        #expect(declarations.map { expectedRuntimeABIReturnType(for: $0) } == [
            RuntimeABICType.intptr.rawValue, RuntimeABICType.noreturn.rawValue,
            RuntimeABICType.noreturn.rawValue, RuntimeABICType.noreturn.rawValue,
            RuntimeABICType.noreturn.rawValue, RuntimeABICType.intptr.rawValue,
        ])

        let actual = try #require(collectBundledKsSymbolNameDeclarations().first { $0.linkName == "kk_await_cancellation" })
        let spec = try #require(RuntimeABISpec.byName[actual.linkName])
        #expect(actual.relativePath == "native/AwaitCancellation.kt")
        #expect(actual.returnType == "Nothing")
        #expect(actual.isSuspend)
        #expect(actual.isExternal)
        #expect(actual.arity == 0)
        #expect(!spec.isThrowing)
        #expect(spec.parameters.map(\.type) == [.intptr])
        #expect(spec.returnType == .intptr)
        #expect(expectedRuntimeABIReturnType(for: actual) == spec.returnTypeString)
    }

    @Test func testKIRHardcodedRuntimeLinkNamesExistInRuntimeABI() throws {
        let runtimeABINames = Set(RuntimeABISpec.allFunctions.map(\.name))
        let compilerCore = packageRoot().appendingPathComponent("Sources/CompilerCore")
        let linkNames = try collectRuntimeLinkNameLiterals(
            under: [
                compilerCore.appendingPathComponent("KIR"),
                compilerCore.appendingPathComponent("Lowering"),
                compilerCore.appendingPathComponent("Sema"),
            ]
        )
        let resolvedLinkNames = Set(linkNames)
        let missing = resolvedLinkNames
            .subtracting(runtimeABINames)
            .subtracting(allowedCompilerExternalLinks)
            .sorted()

        #expect(
            missing.isEmpty,
            Comment(rawValue: "KIR runtime link name literals missing from RuntimeABISpec: \(missing.joined(separator: ", "))")
        )
    }

    @Test func testChannelReceiveValidationUsesPhysicalOutputSlots() throws {
        let actual = try #require(collectBundledKsSymbolNameDeclarations().first { $0.linkName == "kk_channel_receive" })
        let spec = try #require(RuntimeABISpec.byName[actual.linkName])
        #expect(actual.relativePath == "kotlinx/coroutines/channels/Channel.kt")
        #expect(actual.hasReceiver)
        #expect(actual.isSuspend)
        #expect(actual.arity == 0)
        #expect(spec.isThrowing)
        #expect(spec.parameters.map(\.type) == [.intptr, .intptr, .nullableIntptrPointer, .nullableIntptrPointer])
        #expect(spec.returnType == .intptr)
        #expect(runtimeABIArityCandidates(for: actual, specs: [spec]) == [4])
        #expect(expectedRuntimeABIParameterTypeVariants(for: actual) == [[
            RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue,
            RuntimeABICType.nullableIntptrPointer.rawValue,
        ]])
        for count in [1, 2] {
            for throwsChannel in [false, true] {
                let plan = LeanChannelReceiveCallPlanner.plan(argumentCount: count, usesThrownChannel: throwsChannel)
                #expect(plan.contains(.appendContinuationPlaceholder) == (count == 1))
                #expect(plan.contains([.appendOutValueSlot, .appendOutThrownArgument]))
                #expect(plan.contains(.allocateOutThrownSlot) == throwsChannel)
            }
        }

        // A coincident spelling with the wrong declaration shape must not
        // inherit the channel-receive output-slot contract in the scanner.
        let other = bundledKsSymbolNameDeclarations(in: """
        @KsSymbolName("kk_channel_receive")
        external fun receive(): Int
        interface Other {
            @KsSymbolName("kk_channel_receive")
            suspend fun receive(extra: Int): Int
        }
        """, relativePath: "other.kt")
        #expect(other.count == 2)
        #expect(other.map { runtimeABIArityCandidates(for: $0, specs: []) } == [[0], [1, 3]])
        #expect(other.map { expectedRuntimeABIParameterTypes(for: $0) } == [[], Array(repeating: RuntimeABICType.intptr.rawValue, count: 3)])
    }

    @Test func testBundledKsSymbolNameDeclarationsMatchRuntimeABIArity() throws {
        let annotatedDeclarations = try collectBundledKsSymbolNameDeclarations()
        let runtimeBridgeDeclarations = annotatedDeclarations.filter { isRuntimeABIBridgeLinkName($0.linkName) }
        let runtimeABIByName = Dictionary(grouping: RuntimeABISpec.allFunctions, by: \.name)
        var failures: [String] = []

        // Overloads (notably constructors) can share one link name, so a spec is
        // satisfied as soon as any declaration bound to that name matches it.
        for (linkName, declarations) in runtimeBridgeDeclarations.groupedByLinkName {
            guard let specs = runtimeABIByName[linkName], !specs.isEmpty else {
                let paths = declarations.relativePathList
                failures.append("\(linkName) in \(paths) is missing from RuntimeABISpec")
                continue
            }
            let expectedArities: Set<Int>
            if let pinned = rewrittenSuspendBridgeParameterCounts[linkName] {
                expectedArities = [pinned]
            } else {
                expectedArities = Set(declarations.flatMap { runtimeABIArityCandidates(for: $0, specs: specs) })
            }
            if !specs.contains(where: { expectedArities.contains($0.parameters.count) }) {
                let arities = specs.map { "\($0.parameters.count)" }.sorted().joined(separator: ", ")
                let expected = expectedArities.map(String.init).sorted().joined(separator: ", ")
                failures.append(
                    "\(linkName) in \(declarations.relativePathList) has Kotlin arity candidates [\(expected)], RuntimeABI arities [\(arities)]"
                )
            }
        }

        #expect(!runtimeBridgeDeclarations.isEmpty, "Runtime ABI bridge @KsSymbolName coverage should not be empty")
        #expect(
            failures.isEmpty,
            Comment(rawValue: "Bundled @KsSymbolName declarations disagree with RuntimeABISpec: \(failures.joined(separator: "; "))")
        )
    }

    @Test func testBundledKsSymbolNameDeclarationsMatchRuntimeABISignature() throws {
        let annotatedDeclarations = try collectBundledKsSymbolNameDeclarations()
        let runtimeBridgeDeclarations = annotatedDeclarations.filter { isRuntimeABIBridgeLinkName($0.linkName) }
        let runtimeABIByName = Dictionary(grouping: RuntimeABISpec.allFunctions, by: \.name)
        var failures: [String] = []

        for (linkName, declarations) in runtimeBridgeDeclarations.groupedByLinkName {
            guard let specs = runtimeABIByName[linkName], !specs.isEmpty else {
                failures.append("\(linkName) in \(declarations.relativePathList) is missing from RuntimeABISpec")
                continue
            }
            // Constructors allocate the instance, so their ABI shape (nullable message
            // pointer, allocation return) does not follow the value-parameter mapping
            // used for functions. Arity is still validated above.
            let functionDeclarations = declarations.filter { !$0.isConstructor }
            guard !functionDeclarations.isEmpty else {
                continue
            }
            let expectedParameterTypeVariants: [[String]]
            if let pinned = rewrittenSuspendBridgeParameterTypes[linkName] {
                expectedParameterTypeVariants = [canonicalHandleTypes(pinned)]
            } else {
                expectedParameterTypeVariants = functionDeclarations.flatMap {
                    expectedRuntimeABIParameterTypeVariants(for: $0).map(canonicalHandleTypes)
                }
            }
            let expectedReturnTypes: Set<String>
            if let pinnedReturn = rewrittenSuspendBridgeReturnTypes[linkName] {
                expectedReturnTypes = [canonicalHandleType(pinnedReturn)]
            } else {
                expectedReturnTypes = Set(functionDeclarations.compactMap {
                    expectedRuntimeABIReturnType(for: $0).map(canonicalHandleType)
                })
            }
            for spec in specs {
                let actualParameterTypes = spec.parameterTypeStrings
                let coreActual: [String]
                if spec.isThrowing,
                   actualParameterTypes.last == RuntimeABICType.nullableIntptrPointer.rawValue {
                    coreActual = canonicalHandleTypes(actualParameterTypes.dropLast().map { $0 })
                } else {
                    coreActual = canonicalHandleTypes(actualParameterTypes)
                }

                if !expectedParameterTypeVariants.contains(coreActual) {
                    let expected = expectedParameterTypeVariants
                        .map { "[\($0.joined(separator: ", "))]" }
                        .joined(separator: " or ")
                    failures.append(
                        "\(linkName) in \(declarations.relativePathList) has expected ABI parameter types \(expected), but RuntimeABI spec has [\(actualParameterTypes.joined(separator: ", "))]"
                    )
                }
                if !expectedReturnTypes.isEmpty,
                   !expectedReturnTypes.contains(canonicalHandleType(spec.returnTypeString)) {
                    let expected = expectedReturnTypes.sorted().joined(separator: " or ")
                    failures.append(
                        "\(linkName) in \(declarations.relativePathList) has expected ABI return type \(expected), but RuntimeABI spec has \(spec.returnTypeString)"
                    )
                }
            }
        }

        #expect(!runtimeBridgeDeclarations.isEmpty, "Runtime ABI bridge @KsSymbolName coverage should not be empty")
        #expect(
            failures.isEmpty,
            Comment(rawValue: "Bundled @KsSymbolName declarations disagree with RuntimeABISpec: \(failures.joined(separator: "; "))")
        )
    }

    @Test func testBundledNativeCInteropDeclarationsMatchPinnedSignatures() throws {
        let annotatedDeclarations = try collectBundledKsSymbolNameDeclarations()
        let directCInteropDeclarations = annotatedDeclarations.filter { !isRuntimeABIBridgeLinkName($0.linkName) }
        var failures: [String] = []
        var declaredLinkNames: Set<String> = []

        for declaration in directCInteropDeclarations {
            declaredLinkNames.insert(declaration.linkName)
            guard let expected = nativeCInteropFunctionSignatures[declaration.linkName] else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) is neither a RuntimeABI bridge nor a pinned native C interop declaration")
                continue
            }
            guard declaration.isExternal else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) is not external")
                continue
            }
            guard declaration.arity == expected.parameterTypes.count,
                  declaration.valueParameterTypes == expected.parameterTypes
            else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) has Kotlin parameter types \(declaration.valueParameterTypes), pinned native C interop parameter types \(expected.parameterTypes)")
                continue
            }
            guard declaration.returnType == expected.returnType else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) has Kotlin return type \(declaration.returnType ?? "nil"), pinned native C interop return type \(expected.returnType)")
                continue
            }
            guard !declaration.hasReceiver,
                  !declaration.isInObjectScope,
                  !declaration.isSuspend,
                  !declaration.isConstructor
            else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) is not a top-level non-suspend external function")
                continue
            }
            guard !declaration.valueParameterIsVararg.contains(true) else {
                failures.append("\(declaration.linkName) in \(declaration.relativePath) has a vararg parameter")
                continue
            }
        }

        for linkName in pinnedNativeCInteropLinkNames.subtracting(declaredLinkNames).sorted() {
            failures.append("\(linkName) is pinned as native C interop but has no bundled @KsSymbolName declaration")
        }

        #expect(!directCInteropDeclarations.isEmpty, "Native C interop @KsSymbolName coverage should not be empty")
        #expect(
            failures.isEmpty,
            Comment(rawValue: "Bundled native C interop declarations disagree with pinned signatures: \(failures.joined(separator: "; "))")
        )
    }

    @Test func testBundledKsSymbolNameAnnotationsPropagateToSemaExternalLinks() throws {
        let context = try semaContext(from: "fun noop() {}", includeStdlib: true)
        let sema = try #require(context.sema)

        let annotatedSymbols = sema.symbols.allSymbols().filter { symbol in
            guard symbol.kind == .function || symbol.kind == .constructor || symbol.kind == .property || symbol.kind == .object,
                  let fileID = sema.symbols.sourceFileID(for: symbol.id),
                  context.sourceManager.origin(of: fileID)?.isBundledStdlib == true
            else {
                return false
            }
            return sema.symbols.annotations(for: symbol.id).contains {
                $0.annotationFQName == "KsSymbolName"
                    || $0.annotationFQName == "kotlin.internal.KsSymbolName"
            }
        }
        #expect(!annotatedSymbols.isEmpty, "Expected bundled @KsSymbolName symbols in Sema")

        var mismatches: [String] = []
        for symbol in annotatedSymbols {
            guard let annotation = sema.symbols.annotations(for: symbol.id).first(where: {
                $0.annotationFQName == "KsSymbolName"
                    || $0.annotationFQName == "kotlin.internal.KsSymbolName"
            }),
                  let rawArgument = annotation.arguments.first
            else {
                mismatches.append("missing annotation argument for \(symbol.id)")
                continue
            }

            var expectedLink = rawArgument.trimmingCharacters(in: .whitespacesAndNewlines)
            if let equals = expectedLink.firstIndex(of: "=") {
                expectedLink = String(expectedLink[expectedLink.index(after: equals)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            expectedLink = expectedLink.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            let actualLink = sema.symbols.externalLinkName(for: symbol.id)
            if actualLink != expectedLink {
                mismatches.append(
                    "\(symbol.fqName.map { context.interner.resolve($0) }.joined(separator: ".")): expected \(expectedLink), got \(actualLink ?? "nil")"
                )
            }
        }

        #expect(
            mismatches.isEmpty,
            "Bundled @KsSymbolName annotations did not reach Sema externalLinkName: \(mismatches.joined(separator: "; "))"
        )
    }

    private func requiresRuntimeABISpec(_ name: String, isPlatformDeclaration: Bool) -> Bool {
        !isPlatformDeclaration || name.hasPrefix("kk_") || name.hasPrefix("__kk_")
    }

    private var allowedCompilerExternalLinks: Set<String> {
        [
            "kk_for_lowered",
            "kk_int",
            "kk_int_narrow",
            "kk_uint_narrow",
            "kk_lambda_invoke",
            "kk_long",
            "kk_op_add",
            "kk_op_and",
            "kk_op_ishl",
            "kk_op_ishr",
            "kk_op_iushr",
            "kk_op_lshl",
            "kk_op_lshr",
            "kk_op_lushr",
            "kk_op_mul",
            "kk_op_or",
            // Legacy alias spelling that ForLoop lowering still accepts when
            // comparing externalLinkName (the ABI entry is __kk_op_rangeTo).
            "kk_op_rangeTo",
            "kk_op_sub",
            "kk_op_uadd",
            "kk_op_uge",
            "kk_op_ugt",
            "kk_op_ule",
            "kk_op_ult",
            "kk_op_uminus",
            "kk_op_umul",
            "kk_op_uplus",
            "kk_op_usub",
            "kk_program_main",
            "kk_string_struct_get_length",
            "kk_uint",
            "kk_ulong",
            "kk_unknown_callable",
            "__kk_string_struct_get_length",
        ]
    }

    private struct NativeCInteropFunctionSignature {
        let parameterTypes: [String]
        let returnType: String

        init(_ parameterTypes: [String], _ returnType: String) {
            self.parameterTypes = parameterTypes
            self.returnType = returnType
        }
    }

    // Direct C FFI declarations are not implemented by Sources/Runtime, so they
    // intentionally have no RuntimeABISpec entry. Pin their Kotlin-visible FFI
    // signatures here instead of weakening the runtime-bridge checks above.
    private let nativeCInteropFunctionSignatures: [String: NativeCInteropFunctionSignature] = [
        "clock_gettime": .init(["Int", "CPointer<timespec>"], "Int"),
        "pthread_cond_broadcast": .init(["CPointer<pthread_cond_t>"], "Int"),
        "pthread_cond_destroy": .init(["CPointer<pthread_cond_t>"], "Int"),
        "pthread_cond_init": .init(["CPointer<pthread_cond_t>", "CPointer<pthread_condattr_t>?"], "Int"),
        "pthread_cond_signal": .init(["CPointer<pthread_cond_t>"], "Int"),
        "pthread_cond_timedwait": .init(["CPointer<pthread_cond_t>", "CPointer<pthread_mutex_t>", "CPointer<timespec>"], "Int"),
        "pthread_cond_wait": .init(["CPointer<pthread_cond_t>", "CPointer<pthread_mutex_t>"], "Int"),
        "pthread_condattr_destroy": .init(["CPointer<pthread_condattr_t>"], "Int"),
        "pthread_condattr_init": .init(["CPointer<pthread_condattr_t>"], "Int"),
        "pthread_create": .init(["CPointer<pthread_tVar>", "CPointer<pthread_attr_t>?", "CPointer<CFunction<(COpaquePointer?) -> COpaquePointer?>>?", "COpaquePointer?"], "Int"),
        "pthread_equal": .init(["pthread_t", "pthread_t"], "Int"),
        "pthread_get_qos_class_np": .init(["pthread_t", "CPointer<UIntVar>", "CPointer<IntVar>"], "Int"),
        "pthread_join": .init(["pthread_t", "CPointer<COpaquePointerVar>?"], "Int"),
        "pthread_mutex_destroy": .init(["CPointer<pthread_mutex_t>"], "Int"),
        "pthread_mutex_init": .init(["CPointer<pthread_mutex_t>", "CPointer<pthread_mutexattr_t>?"], "Int"),
        "pthread_mutex_lock": .init(["CPointer<pthread_mutex_t>"], "Int"),
        "pthread_mutex_unlock": .init(["CPointer<pthread_mutex_t>"], "Int"),
        "pthread_mutexattr_destroy": .init(["CPointer<pthread_mutexattr_t>"], "Int"),
        "pthread_mutexattr_init": .init(["CPointer<pthread_mutexattr_t>"], "Int"),
        "pthread_mutexattr_settype": .init(["CPointer<pthread_mutexattr_t>", "Int"], "Int"),
        "pthread_override_qos_class_end_np": .init(["pthread_override_t?"], "Int"),
        "pthread_override_qos_class_start_np": .init(["pthread_t", "qos_class_t", "Int"], "pthread_override_t?"),
        "pthread_self": .init([], "pthread_t"),
        "qos_class_self": .init([], "qos_class_t"),
    ]

    private var pinnedNativeCInteropLinkNames: Set<String> {
        Set(nativeCInteropFunctionSignatures.keys)
    }

    private func isRuntimeABIBridgeLinkName(_ linkName: String) -> Bool {
        linkName.hasPrefix("kk_") || linkName.hasPrefix("__kk_")
    }

    private func packageRoot(file: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(file)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func collectRuntimeLinkNameLiterals(under roots: [URL]) throws -> Set<String> {
        var names: Set<String> = []
        for root in roots {
            names.formUnion(try collectRuntimeLinkNameLiterals(under: root))
        }
        return names
    }

    private func collectRuntimeLinkNameLiterals(under root: URL) throws -> Set<String> {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var names: Set<String> = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
            let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard resourceValues.isRegularFile == true else { continue }
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            names.formUnion(runtimeLinkNameLiterals(in: source))
        }
        return names
    }

    fileprivate struct BundledKsSymbolNameDeclaration: Sendable {
        let linkName: String
        let isExternal: Bool
        let reifiedRuntimeTokenCount: Int
        let arity: Int
        let functionTypedParameterCount: Int
        let hasReceiver: Bool
        let isInObjectScope: Bool
        let isSuspend: Bool
        let receiverType: String?
        let valueParameterTypes: [String]
        let valueParameterIsVararg: [Bool]
        let returnType: String?
        let isConstructor: Bool
        let relativePath: String
    }

    // These three checks read the same immutable checkout in a test process.
    // Share the complete inventory or its scan error, never a partial result.
    private static let bundledDeclarationSnapshot: Result<[BundledKsSymbolNameDeclaration], Error> = Result {
        try RuntimeABIExternalLinkValidationTests().scanBundledKsSymbolNameDeclarations()
    }

    private func collectBundledKsSymbolNameDeclarations() throws -> [BundledKsSymbolNameDeclaration] {
        try Self.bundledDeclarationSnapshot.get()
    }

    private func scanBundledKsSymbolNameDeclarations() throws -> [BundledKsSymbolNameDeclaration] {
        let stdlibRoot = packageRoot().appendingPathComponent("Sources/CompilerCore/Stdlib")
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: stdlibRoot,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var declarations: [BundledKsSymbolNameDeclaration] = []
        for case let fileURL as URL in enumerator where fileURL.pathExtension == "kt" {
            let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard resourceValues.isRegularFile == true else { continue }
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            let relativePath = fileURL.path.replacingOccurrences(of: stdlibRoot.path + "/", with: "")
            declarations.append(
                contentsOf: bundledKsSymbolNameDeclarations(in: source, relativePath: relativePath)
            )
        }
        return declarations
    }

    private enum ScopeKind { case classLike, objectLike }

    private struct ScopeEntry {
        let depth: Int
        let kind: ScopeKind
    }

    private func bundledKsSymbolNameDeclarations(
        in source: String,
        relativePath: String
    ) -> [BundledKsSymbolNameDeclaration] {
        var declarations: [BundledKsSymbolNameDeclaration] = []
        var pendingLinkNames: [String] = []
        var pendingScope: ScopeEntry?
        var pendingScopeKind: ScopeKind?
        var braceDepth = 0
        var scopeStack: [ScopeEntry] = []
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        for (index, line) in lines.enumerated() {
            let kind = scopeKind(for: line)
            let delta = braceDelta(in: line)
            if delta < 0, let top = scopeStack.last, top.depth == braceDepth {
                scopeStack.removeLast()
            }
            braceDepth += delta
            if delta > 0 {
                // A class or object header may put its opening brace on the
                // final line of a multiline constructor/supertype list.
                // Carry the declaration kind until that brace is observed.
                if let openedScopeKind = kind ?? pendingScopeKind {
                    scopeStack.append(ScopeEntry(depth: braceDepth, kind: openedScopeKind))
                }
                pendingScopeKind = nil
            } else if let kind {
                pendingScopeKind = kind
            }

            if let linkName = ksSymbolNameArgument(in: line) {
                if pendingLinkNames.isEmpty {
                    pendingScope = scopeStack.last
                }
                pendingLinkNames.append(linkName)

                // Primary constructors may put @KsSymbolName on the same
                // class-header line as `constructor(`. Consume that
                // annotation here so it does not attach to the first `fun`
                // in the class body, while still checking the constructor's
                // source-parameter arity against the runtime ABI.
                if line.contains("constructor(") {
                    if let constructorHeader = functionHeader(startingAt: index, in: lines),
                       let signature = functionSignatureInfo(in: constructorHeader)
                    {
                        for constructorLinkName in pendingLinkNames {
                            declarations.append(
                                BundledKsSymbolNameDeclaration(
                                    linkName: constructorLinkName,
                                    isExternal: false,
                                    reifiedRuntimeTokenCount: 0,
                                    arity: signature.valueParameterTypes.count,
                                    functionTypedParameterCount: signature.functionTypedParameterCount,
                                    hasReceiver: false,
                                    isInObjectScope: false,
                                    isSuspend: false,
                                    receiverType: nil,
                                    valueParameterTypes: signature.valueParameterTypes,
                                    valueParameterIsVararg: signature.valueParameterIsVararg,
                                    returnType: nil,
                                    isConstructor: true,
                                    relativePath: relativePath
                                )
                            )
                        }
                    }
                    pendingLinkNames.removeAll()
                    pendingScope = nil
                }
                if propertyFunctionHeader(in: line) == nil, kind != .objectLike { continue }
            }

            if kind == .objectLike, !pendingLinkNames.isEmpty {
                for linkName in pendingLinkNames {
                    declarations.append(BundledKsSymbolNameDeclaration(
                        linkName: linkName,
                        isExternal: false,
                        reifiedRuntimeTokenCount: 0,
                        arity: 0,
                        functionTypedParameterCount: 0,
                        hasReceiver: false,
                        isInObjectScope: false,
                        isSuspend: false,
                        receiverType: nil,
                        valueParameterTypes: [],
                        valueParameterIsVararg: [],
                        returnType: "Any",
                        isConstructor: false,
                        relativePath: relativePath
                    ))
                }
                pendingLinkNames.removeAll()
                pendingScope = nil
                continue
            }

            // Constructors carry their own lowering (the runtime allocates the
            // object) and have no `fun` header to derive a signature from, so
            // their annotations must not leak onto the next function below.
            if isConstructorDeclaration(line) {
                pendingLinkNames.removeAll()
                pendingScope = nil
                continue
            }

            guard !pendingLinkNames.isEmpty,
                  let functionHeader = propertyFunctionHeader(in: line)
                    ?? functionHeader(startingAt: index, in: lines)
            else {
                continue
            }
            let isExternal = functionHeader
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
                .contains { $0 == "external" }
            func carriesReifiedTokens(_ link: String) -> Bool {
                isExternal && isRuntimeABIBridgeLinkName(link) && !CallLowerer.isSourceBackedLinkName(link)
            }
            guard let signature = functionSignatureInfo(in: functionHeader,
                countsRuntimeReifiedTokens: pendingLinkNames.contains(where: carriesReifiedTokens))
            else { continue }
            // A constructor allocates the instance instead of receiving one, so it has no
            // receiver parameter even though it is declared inside a class scope.
            let isConstructor = headerIsConstructor(functionHeader)
            let scopeKind = pendingScope?.kind
            let isInObjectScope = scopeKind == .objectLike
            let hasReceiver = !isConstructor
                && ((scopeKind == .classLike) || (signature.reifiedTypeParameterCount > 0
                    ? signature.receiverType != nil : functionHeaderHasExtensionReceiver(functionHeader)))
            let isSuspend = functionHeader.contains("suspend fun")
            for linkName in pendingLinkNames {
                declarations.append(
                    BundledKsSymbolNameDeclaration(
                        linkName: linkName,
                        isExternal: isExternal,
                        reifiedRuntimeTokenCount: carriesReifiedTokens(linkName) ? signature.reifiedTypeParameterCount : 0,
                        arity: signature.valueParameterTypes.count,
                        functionTypedParameterCount: signature.functionTypedParameterCount,
                        hasReceiver: hasReceiver,
                        isInObjectScope: isInObjectScope,
                        isSuspend: isSuspend,
                        receiverType: signature.receiverType,
                        valueParameterTypes: signature.valueParameterTypes,
                        valueParameterIsVararg: signature.valueParameterIsVararg,
                        returnType: signature.returnType,
                        isConstructor: isConstructor,
                        relativePath: relativePath
                    )
                )
            }
            pendingLinkNames.removeAll()
            pendingScope = nil
        }

        return declarations
    }

    private func isConstructorDeclaration(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix("//") && !trimmed.hasPrefix("*") else { return false }
        guard let range = trimmed.range(of: "constructor(") else { return false }
        let prefix = trimmed[..<range.lowerBound]
        return prefix.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .allSatisfy { ["public", "internal", "private", "protected"].contains(String($0)) }
    }

    private func ksSymbolNameArgument(in line: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"@KsSymbolName\(\s*(?:name\s*=\s*)?"([^"]+)"\s*\)"#) else {
            return nil
        }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let valueRange = Range(match.range(at: 1), in: line)
        else {
            return nil
        }
        return String(line[valueRange])
    }

    private func functionHeader(startingAt index: Int, in lines: [String]) -> String? {
        var header = ""
        var parameterParenDepth = 0
        var sawParameterParen = false
        for line in lines[index...] {
            // A property consumes its own annotation in the outer scanner.
            // Do not scan across it from a blank/comment line and accidentally
            // attach that annotation to a later function declaration.
            if propertyFunctionHeader(in: line) != nil { return nil }
            header += " " + line.trimmingCharacters(in: .whitespacesAndNewlines)
            for character in line {
                if character == "(" {
                    parameterParenDepth += 1
                    sawParameterParen = true
                } else if character == ")", sawParameterParen {
                    parameterParenDepth -= 1
                    if parameterParenDepth == 0 {
                        let trimmed = header.trimmingCharacters(in: .whitespaces)
                        if trimmed.contains(" fun ") || trimmed.hasPrefix("fun ") {
                            return header
                        }
                        if headerIsConstructor(header) {
                            return header
                        }
                    }
                }
            }
        }
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        if header.contains(" fun ") || trimmed.hasPrefix("fun ") {
            return header
        }
        return headerIsConstructor(header) ? header : nil
    }

    private func headerIsConstructor(_ header: String) -> Bool {
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        return header.contains(" constructor(") || trimmed.hasPrefix("constructor(")
    }

    private func propertyFunctionHeader(in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix("//"), !trimmed.hasPrefix("*") else { return nil }
        // A leading property type-parameter list may contain bound colons.
        // Strip it before finding the actual receiver/name and result type.
        var declaration = trimmed
        let genericPrefix = trimmed.range(of: #"\b(?:val|var)\s+<"#, options: .regularExpression)
        if let genericPrefix {
            let start = trimmed.index(before: genericPrefix.upperBound)
            var depth = 0
            var previous: Character?
            var end: String.Index?
            for index in trimmed.indices[start...] {
                let character = trimmed[index]
                if character == "<" { depth += 1 }
                if character == ">", previous != "-" {
                    depth -= 1
                    if depth == 0 { end = trimmed.index(after: index); break }
                }
                previous = character
            }
            guard let end else { return nil }
            declaration = String(trimmed[..<start]) + trimmed[end...]
        }
        guard let regex = try? NSRegularExpression(pattern: #"\b(?:val|var)\s+([^:]+):\s*([^={]+)"#),
              let match = regex.firstMatch(in: declaration, range: NSRange(declaration.startIndex..., in: declaration)),
              let nameRange = Range(match.range(at: 1), in: declaration),
              let typeRange = Range(match.range(at: 2), in: declaration)
        else { return nil }
        let name = declaration[nameRange].trimmingCharacters(in: .whitespaces)
        let type = declaration[typeRange].trimmingCharacters(in: .whitespaces)
        guard genericPrefix == nil || name.contains(".") else { return nil }
        return "fun \(name)(): \(type)"
    }

    private struct FunctionSignatureInfo {
        let reifiedTypeParameterCount: Int
        let receiverType: String?
        let valueParameterTypes: [String]
        let valueParameterIsVararg: [Bool]
        let returnType: String?

        var functionTypedParameterCount: Int {
            valueParameterTypes.filter { $0.contains("->") }.count
        }
    }

    private func functionSignatureInfo(in header: String, countsRuntimeReifiedTokens: Bool = false) -> FunctionSignatureInfo? {
        let suffix: Substring
        if let funRange = header.range(of: "fun ") {
            suffix = header[funRange.upperBound...]
        } else if let constructorRange = header.range(of: "constructor") {
            suffix = header[constructorRange.upperBound...]
        } else {
            return nil
        }
        let typeParameters = countsRuntimeReifiedTokens ? leadingFunctionTypeParameters(in: suffix) : nil
        // A function-type bound can contain parentheses before the actual
        // parameter list. Only change this path for explicit reified binders.
        let parameterStart = typeParameters.flatMap { $0.reifiedCount > 0 ? $0.end : nil } ?? suffix.startIndex
        guard let openParen = suffix[parameterStart...].firstIndex(of: "(") else {
            return nil
        }
        let namePrefix = suffix[parameterStart..<openParen].trimmingCharacters(in: .whitespacesAndNewlines)
        let receiverType = namePrefix.lastIndex(of: ".").map {
            String(namePrefix[..<$0]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var parenDepth = 0
        var closeParen: String.Index?
        var index = openParen
        while index < suffix.endIndex {
            let character = suffix[index]
            if character == "(" {
                parenDepth += 1
            } else if character == ")" {
                parenDepth -= 1
                if parenDepth == 0 {
                    closeParen = index
                    break
                }
            }
            index = suffix.index(after: index)
        }
        guard let closeParen else {
            return nil
        }

        let parameters = suffix[suffix.index(after: openParen)..<closeParen]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var valueParameterTypes: [String] = []
        var valueParameterIsVararg: [Bool] = []
        for parameter in splitTopLevelCommaSeparated(parameters) {
            guard let colon = parameter.firstIndex(of: ":") else {
                continue
            }
            let namePart = parameter[..<colon]
            let isVararg = namePart
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
                .contains("vararg")
            let suffix = parameter[parameter.index(after: colon)...]
            let typePart = suffix.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            valueParameterTypes.append(String(typePart).trimmingCharacters(in: .whitespacesAndNewlines))
            valueParameterIsVararg.append(isVararg)
        }

        let remainder = suffix[suffix.index(after: closeParen)...]
        var returnType: String?
        if let colon = remainder.firstIndex(of: ":") {
            returnType = String(remainder[remainder.index(after: colon)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return FunctionSignatureInfo(
            reifiedTypeParameterCount: typeParameters?.reifiedCount ?? 0,
            receiverType: receiverType,
            valueParameterTypes: valueParameterTypes,
            valueParameterIsVararg: valueParameterIsVararg,
            returnType: returnType
        )
    }

    // Count only explicit top-level reified binders. A nested bound may
    // itself contain commas, type arguments or function-type arrows.
    private func leadingFunctionTypeParameters(in suffix: Substring) -> (end: String.Index, reifiedCount: Int)? {
        let text = suffix.drop(while: \.isWhitespace)
        guard text.first == "<" else { return nil }
        var angleDepth = 0
        var parenDepth = 0
        var previous: Character?
        var binderStart = text.index(after: text.startIndex)
        var reifiedCount = 0
        func countBinder(endingAt index: String.Index) {
            let words = text[binderStart..<index].split(whereSeparator: \.isWhitespace)
            if words.first == "reified", words.count > 1 { reifiedCount += 1 }
        }
        for index in text.indices {
            let character = text[index]
            switch character {
            case "<": angleDepth += 1
            case "(": parenDepth += 1
            case ")":
                parenDepth -= 1
                guard parenDepth >= 0 else { return nil }
            case "," where angleDepth == 1 && parenDepth == 0:
                countBinder(endingAt: index)
                binderStart = text.index(after: index)
            case ">" where previous != "-":
                angleDepth -= 1
                if angleDepth == 0 {
                    guard parenDepth == 0 else { return nil }
                    countBinder(endingAt: index)
                    return (text.index(after: index), reifiedCount)
                }
            default: break
            }
            previous = character
        }
        return nil
    }

    private func splitTopLevelCommaSeparated(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var nestedParens = 0
        var nestedAngles = 0
        for character in text {
            switch character {
            case "(":
                nestedParens += 1
            case ")":
                nestedParens -= 1
            case "<":
                nestedAngles += 1
            case ">" where nestedAngles > 0:
                nestedAngles -= 1
            case "," where nestedParens == 0 && nestedAngles == 0:
                parts.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
                current.removeAll()
                continue
            default:
                break
            }
            current.append(character)
        }
        parts.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
        return parts.filter { !$0.isEmpty }
    }

    private func functionHeaderHasExtensionReceiver(_ header: String) -> Bool {
        guard let funRange = header.range(of: "fun "),
              let openParen = header[funRange.upperBound...].firstIndex(of: "(")
        else {
            return false
        }
        let declarator = header[funRange.upperBound..<openParen]
        return declarator.contains(".")
    }

    /// Link names whose calls CoroutineLoweringPass rewrites to an emitted ABI
    /// that does not linearize from the declared source parameters: the suspend
    /// block lowers to a single entry-point slot and the timeout bridges' thrown
    /// channel arrives through the call's own thrownResult. The spec records the
    /// emitted shape; the pinned parameter types below cover only the emitted
    /// value arguments, the part the signature check compares a throwing spec on.
    private let rewrittenSuspendBridgeParameterCounts: [String: Int] = [
        // The `suspend () -> T` receiver lowers to a single boxed function
        // value; the throwing bridge appends the outThrown slot.
        "__kk_start_coroutine_cancellable": 3,
        runtimeABIName(.withTimeout): 4,
        runtimeABIName(.withTimeoutOrNull): 3,
        runtimeABIName(.withTimeoutOrNullThrowing): 4,
        "__kk_flow_flat_map_latest_external": 3,
    ]
    /// Link names whose declared signatures the test's signature scanner
    /// cannot linearize into an expected ABI return type: a parenthesized
    /// receiver such as `(suspend () -> T)` is mistaken for the parameter
    /// list, so the text after it parses as a bogus return type. The spec's
    /// recorded return type is authoritative for these bridges.
    private let rewrittenSuspendBridgeReturnTypes: [String: String] = [
        "__kk_start_coroutine_cancellable": RuntimeABICType.void.rawValue,
    ]
    private let rewrittenSuspendBridgeParameterTypes: [String: [String]] = [
        "__kk_start_coroutine_cancellable": [
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
        ],
        runtimeABIName(.withTimeout): [
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
        ],
        runtimeABIName(.withTimeoutOrNull): [
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
        ],
        runtimeABIName(.withTimeoutOrNullThrowing): [
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
        ],
        // The latest-flow bridge receives the flow handle plus the suspend
        // mapper as a single boxed function-value slot (the runtime resolves
        // it via runtimeFunctionValueBox), then appends the outThrown slot.
        "__kk_flow_flat_map_latest_external": [
            RuntimeABICType.intptr.rawValue,
            RuntimeABICType.intptr.rawValue,
        ],
    ]

    private func runtimeABIArityCandidates(
        for declaration: BundledKsSymbolNameDeclaration,
        specs: [RuntimeABIFunctionSpec]
    ) -> Set<Int> {
        // A linked reified binder has a required word-sized token, not an
        // optional extra slot. Keep legacy arity candidates for other calls.
        var candidates = declaration.reifiedRuntimeTokenCount == 0 ? Set([declaration.arity]) : Set<Int>()
        var loweredArity = declaration.arity
        if declaration.hasReceiver {
            loweredArity += 1
        }
        if specs.contains(where: { $0.functionResultTypeToken != nil }) {
            loweredArity += 1
        } else {
            loweredArity += declaration.reifiedRuntimeTokenCount
        }
        if !usesCoroutineBlockEntryPoint(declaration) {
            loweredArity += declaration.functionTypedParameterCount
        }
        // A `vararg` value parameter lowers to a (packed array pointer, count)
        // pair in the runtime ABI (see CallSupportLowerer's kk_array_of path),
        // so each vararg contributes one extra count parameter.
        loweredArity += declaration.valueParameterIsVararg.filter { $0 }.count
        // Suspend functions carry the opaque continuation as the final ABI
        // argument after their source-level receiver and value parameters.
        if declaration.isSuspend {
            loweredArity += 1
        }
        if specs.contains(where: {
            $0.isThrowing && $0.parameterTypeStrings.last == RuntimeABICType.nullableIntptrPointer.rawValue
        }) {
            loweredArity += 1
        }
        if let shape = channelReceiveABIShape(for: declaration) { return [shape.arity] }
        candidates.insert(loweredArity)
        if declaration.isInObjectScope {
            // Object / companion object members may or may not pass the object
            // receiver across the ABI; include both possibilities.
            candidates.insert(loweredArity + 1)
        }
        if declaration.linkName.hasSuffix("_flat") {
            var flatCount = 0
            if declaration.hasReceiver {
                if let receiverType = declaration.receiverType {
                    flatCount += flatABIParameterCount(for: receiverType)
                } else {
                    // Class / companion / object members have an implicit non-String receiver.
                    flatCount += 1
                }
            }
            flatCount += declaration.valueParameterTypes.reduce(0) { partialResult, type in
                partialResult + flatABIParameterCount(for: type)
            }
            if normalizedKotlinType(declaration.returnType) == "String" {
                flatCount += 3
            }
            if specs.contains(where: {
                $0.isThrowing && $0.parameterTypeStrings.last == RuntimeABICType.nullableIntptrPointer.rawValue
            }) {
                flatCount += 1
            }
            flatCount += declaration.reifiedRuntimeTokenCount
            candidates.insert(flatCount)
            if declaration.isInObjectScope {
                // Object / companion object receiver is a single intptr (non-String).
                candidates.insert(flatCount + 1)
            }
        }
        return candidates
    }

    private func flatABIParameterCount(for type: String?) -> Int {
        normalizedKotlinType(type) == "String" ? 4 : (type == nil ? 0 : 1)
    }

    private func usesCoroutineBlockEntryPoint(_ declaration: BundledKsSymbolNameDeclaration) -> Bool {
        declaration.isSuspend
            && [runtimeABIName(.withTimeout), runtimeABIName(.withTimeoutOrNull), runtimeABIName(.withTimeoutOrNullThrowing)].contains(declaration.linkName)
            && declaration.valueParameterTypes.count == 2
            && isFunctionType(declaration.valueParameterTypes[1])
    }

    private func normalizedKotlinType(_ type: String?) -> String {
        guard let type else { return "" }
        return type
            .replacingOccurrences(of: "?", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func braceDelta(in line: String) -> Int {
        var delta = 0
        for character in line {
            if character == "{" {
                delta += 1
            } else if character == "}" {
                delta -= 1
            }
        }
        return delta
    }

    private func scopeKind(for line: String) -> ScopeKind? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.hasPrefix("//") && !trimmed.hasPrefix("*") else {
            return nil
        }
        // class / interface / enum class / annotation class / sealed interface / fun interface
        let classLikePattern = #"^\s*(?:(?:public|private|internal|protected|sealed|abstract|data|value|inline|open|final|expect|actual|enum|annotation|fun)\s+)*(?:class|interface)\b"#
        // object / companion object / data object
        let objectPattern = #"^\s*(?:(?:public|private|internal|protected|inline|companion|data)\s+)*(?:companion\s+)?object\b"#
        let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        if let regex = try? NSRegularExpression(pattern: classLikePattern),
           regex.firstMatch(in: trimmed, range: range) != nil {
            return .classLike
        }
        if let regex = try? NSRegularExpression(pattern: objectPattern),
           regex.firstMatch(in: trimmed, range: range) != nil {
            return .objectLike
        }
        return nil
    }

    private let flatStringParameterTypes: [String] = [
        RuntimeABICType.nullableConstUInt8Pointer.rawValue,
        RuntimeABICType.intptr.rawValue,
        RuntimeABICType.intptr.rawValue,
        RuntimeABICType.intptr.rawValue,
    ]

    // The NativeEmitter direct-call route explicitly handles kk_channel_receive
    // using this planner: its status result is not the Kotlin received value.
    // Derive the extra physical slots from the same planner, only for the
    // annotated suspend receiver declaration with no source value arguments.
    private func channelReceiveABIShape(for declaration: BundledKsSymbolNameDeclaration) -> (core: [String], arity: Int)? {
        guard declaration.linkName == "kk_channel_receive", declaration.hasReceiver,
              declaration.isSuspend, declaration.arity == 0,
              !declaration.isConstructor, !declaration.isInObjectScope
        else { return nil }
        let word = RuntimeABICType.intptr.rawValue
        var core = [word, word] // receiver, hidden continuation
        let plan = LeanChannelReceiveCallPlanner.plan(argumentCount: core.count, usesThrownChannel: true)
        if plan.contains(.appendContinuationPlaceholder) { core.append(word) }
        if plan.contains(.appendOutValueSlot) { core.append(RuntimeABICType.nullableIntptrPointer.rawValue) }
        // The signature checker already removes the actual thrown slot.
        return (core, core.count + (plan.contains(.appendOutThrownArgument) ? 1 : 0))
    }

    private func expectedRuntimeABIParameterTypeVariants(for declaration: BundledKsSymbolNameDeclaration) -> [[String]] {
        let base = expectedRuntimeABIParameterTypes(for: declaration)
        if declaration.isInObjectScope && !declaration.hasReceiver {
            return [
                base,
                [RuntimeABICType.intptr.rawValue] + base,
            ]
        }
        return [base]
    }

    private func expectedRuntimeABIParameterTypes(for declaration: BundledKsSymbolNameDeclaration) -> [String] {
        if let shape = channelReceiveABIShape(for: declaration) { return shape.core }
        let isFlat = declaration.linkName.hasSuffix("_flat")
        var types: [String] = []
        if declaration.hasReceiver {
            if let receiverType = declaration.receiverType,
               normalizedKotlinType(receiverType) == "String",
               isFlat {
                types.append(contentsOf: flatStringParameterTypes)
            } else {
                types.append(RuntimeABICType.intptr.rawValue)
            }
        }
        for (index, parameterType) in declaration.valueParameterTypes.enumerated() {
            // Timeout lowering stores captures in the continuation and passes
            // only the block entry point, not a (function, closure) pair.
            if index == 1, usesCoroutineBlockEntryPoint(declaration) {
                types.append(RuntimeABICType.intptr.rawValue)
                continue
            }
            if index < declaration.valueParameterIsVararg.count,
               declaration.valueParameterIsVararg[index] {
                // vararg -> (packed array pointer, element count)
                types.append(RuntimeABICType.intptr.rawValue)
                types.append(RuntimeABICType.intptr.rawValue)
                continue
            }
            types.append(contentsOf: expectedRuntimeABIParameterTypes(for: parameterType, isFlat: isFlat))
        }
        // The coroutine lowering appends the continuation after all source
        // parameters. Throwing declarations may append their outThrown slot
        // after this continuation; that slot is stripped by the caller above.
        if declaration.isSuspend {
            types.append(RuntimeABICType.intptr.rawValue)
        }
        if RuntimeABISpec.byName[declaration.linkName]?.functionResultTypeToken != nil {
            types.append(RuntimeABICType.intptr.rawValue)
        } else {
            types.append(contentsOf: Array(repeating: RuntimeABICType.intptr.rawValue, count: declaration.reifiedRuntimeTokenCount))
        }
        // KSP-717: a "_flat" bridge returning String reconstructs its result
        // out-of-band, via three nullable intptr* out-params (length,
        // byteCount, hash) appended after the source parameters -- mirrors
        // the arity-side "+3" in runtimeABIArityCandidates.
        if isFlat && normalizedKotlinType(declaration.returnType) == "String" {
            types.append(contentsOf: Array(repeating: RuntimeABICType.nullableIntptrPointer.rawValue, count: 3))
        }
        return types
    }

    private func expectedRuntimeABIParameterTypes(for kotlinType: String, isFlat: Bool) -> [String] {
        let normalized = normalizedKotlinType(kotlinType)
        if isFunctionType(normalized) {
            return [RuntimeABICType.intptr.rawValue, RuntimeABICType.intptr.rawValue]
        }
        if isFlat && normalized == "String" {
            return flatStringParameterTypes
        }
        return [RuntimeABICType.intptr.rawValue]
    }

    private func expectedRuntimeABIReturnType(for declaration: BundledKsSymbolNameDeclaration) -> String? {
        guard let returnType = declaration.returnType else { return nil }
        let isFlat = declaration.linkName.hasSuffix("_flat")
        let normalized = normalizedKotlinType(returnType)
        if isFlat && normalized == "String" {
            return RuntimeABICType.nullableUInt8Pointer.rawValue
        }
        if normalized == "Nothing" {
            // A suspend runtime entry can return COROUTINE_SUSPENDED even
            // when its logical Kotlin result is bottom. Never treat that
            // physical return as a non-suspending noreturn function.
            if returnType == "Nothing", declaration.isSuspend, declaration.isExternal,
               isRuntimeABIBridgeLinkName(declaration.linkName),
               !CallLowerer.isSourceBackedLinkName(declaration.linkName) {
                return RuntimeABICType.intptr.rawValue
            }
            return RuntimeABICType.noreturn.rawValue
        }
        return RuntimeABICType.intptr.rawValue
    }

    /// Object handles cross the ABI either as `intptr_t` or as an opaque
    /// pointer; both spellings describe the same single-word value.
    private func canonicalHandleTypes(_ types: [String]) -> [String] {
        types.map(canonicalHandleType)
    }

    private func canonicalHandleType(_ type: String) -> String {
        switch type {
        case RuntimeABICType.opaquePointer.rawValue, RuntimeABICType.nullableOpaquePointer.rawValue:
            RuntimeABICType.intptr.rawValue
        default:
            type
        }
    }

    private func isFunctionType(_ type: String) -> Bool {
        type.contains("->")
    }

    private func runtimeLinkNameLiterals(in source: String) -> Set<String> {
        let patterns = [
            #"interner\.intern\("(kk_[A-Za-z0-9_]+)"\)"#,
            #"(?:==|!=)\s*"(kk_[A-Za-z0-9_]+)""#,
            // Catch kk_ literals stored in variables ending in "Name" (e.g. createCalleeName: "kk_...")
            #"\w+Name\s*:\s*"(kk_[A-Za-z0-9_]+)""#,
        ]
        var names: Set<String> = []
        let sourceRange = NSRange(source.startIndex..<source.endIndex, in: source)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }
            for match in regex.matches(in: source, range: sourceRange) {
                guard let matchRange = Range(match.range(at: 1), in: source) else {
                    continue
                }
                names.insert(String(source[matchRange]))
            }
        }
        return names
    }
}

private extension [RuntimeABIExternalLinkValidationTests.BundledKsSymbolNameDeclaration] {
    var groupedByLinkName: [(String, Self)] {
        Dictionary(grouping: self, by: \.linkName)
            .sorted { $0.key < $1.key }
            .map { ($0.key, $0.value) }
    }

    var relativePathList: String {
        Set(map(\.relativePath)).sorted().joined(separator: ", ")
    }
}

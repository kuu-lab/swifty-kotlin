@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport
import RuntimeABI

@Suite
struct IterableRangeNullableContainsTests {
    @Test func progressionAndRangeInterfacesAreSourceBacked() throws {
        let ctx = try semaContext(from: "fun main() {}", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)

        for name in [
            "IntProgression", "LongProgression", "CharProgression", "UIntProgression", "ULongProgression",
            "ClosedRange", "ClosedFloatingPointRange", "OpenEndRange",
        ] {
            let fqName = ["kotlin", "ranges", name].map(ctx.interner.intern)
            let symbol = try #require(sema.symbols.lookup(fqName: fqName), "Missing \(name)")
            #expect(sema.symbols.isSourceBackedSymbol(symbol), "\(name) must come from bundled Kotlin source")
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.synthetic) == false)
        }

        for name in ["until", "rangeUntil", "downTo", "step"] {
            let fqName = ["kotlin", "ranges", name].map(ctx.interner.intern)
            let symbols = sema.symbols.lookupAll(fqName: fqName)
            #expect(!symbols.isEmpty, "Missing source declarations for \(name)")
            #expect(symbols.allSatisfy(sema.symbols.isSourceBackedSymbol), "\(name) must be source-backed")
        }
    }

    @Test func openEndRangeContainsMemberAndCrossWidthExtensionDoNotOverlap() throws {
        let ctx = try semaContext(from: """
        fun exact(range: OpenEndRange<Int>, value: Int): Boolean = value in range
        fun crossWidth(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(value)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102"
                && $0.message.contains("'kotlin.ranges.OpenEndRange'")
                && $0.message.contains("'contains'")
        })
        let sema = try #require(ctx.sema)
        let memberFQName = ["kotlin", "ranges", "OpenEndRange", "contains"].map(ctx.interner.intern)
        let members = sema.symbols.lookupAll(fqName: memberFQName)
            .filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(members.count == 1)
        let member = try #require(members.first)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        #expect(sema.symbols.externalLinkName(for: member) == "__kk_range_contains")

        let callees = sema.bindings.callBindings
            .filter { expression, _ in isUserSourceExpr(expression, in: ctx) }
            .map { $0.value.chosenCallee }
        #expect(callees.count == 2)
        #expect(callees.contains(member))
        let extensionCallee = try #require(callees.first { $0 != member })
        let extensionInfo = try #require(sema.symbols.symbol(extensionCallee))
        let extensionSignature = try #require(sema.symbols.functionSignature(for: extensionCallee))
        #expect(extensionInfo.fqName == ["kotlin", "ranges", "contains"].map(ctx.interner.intern))
        #expect(sema.symbols.isSourceBackedSymbol(extensionCallee))
        #expect(extensionSignature.parameterTypes == [sema.types.longType])
    }

    @Test func nullableCallsAndOperatorsBindToSourceExtensions() throws {
        let ctx = try semaContext(from: """
        fun check(range: IntRange, value: Int?): Boolean = range.contains(value)
        fun checkNull(range: IntRange): Boolean = range.contains(null)
        fun checkIn(range: IntRange, value: Int?): Boolean = value in range
        fun checkNotIn(range: IntRange, value: Int?): Boolean = value !in range
        fun checkLong(range: LongRange, value: Long?): Boolean = range.contains(value)
        fun checkChar(range: CharRange, value: Char?): Boolean = range.contains(value)
        fun checkUInt(range: UIntRange, value: UInt?): Boolean = range.contains(value)
        fun checkULong(range: ULongRange, value: ULong?): Boolean = range.contains(value)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var bindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "contains"
            else { continue }
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            #expect(signature.typeParameterSymbols.isEmpty)
            #expect(sema.types.nullability(of: signature.parameterTypes[0]) == .nullable)
            #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
            bindings += 1
        }
        #expect(bindings == 8)
    }

    @Test func allFourUpstreamDeclarationsArePresent() throws {
        let ctx = try semaContext(from: "fun noop() {}", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols.lookupAll(fqName: ["kotlin", "ranges", "contains"].map(ctx.interner.intern))
        let nullableGenericOverloads = symbols.filter {
            guard let signature = sema.symbols.functionSignature(for: $0),
                  signature.typeParameterSymbols.count == 2,
                  let receiver = signature.receiverType,
                  case .typeParam = sema.types.kind(of: receiver),
                  signature.parameterTypes.count == 1
            else { return false }
            return sema.types.nullability(of: signature.parameterTypes[0]) == .nullable
        }
        #expect(nullableGenericOverloads.count == 4)
        #expect(nullableGenericOverloads.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
        let collectionContains = sema.symbols.lookupAll(fqName: ["kotlin", "collections", "contains"].map(ctx.interner.intern))
        #expect(collectionContains.contains { candidate in
            sema.symbols.functionSignature(for: candidate)?.typeParameterSymbols.contains { parameter in
                sema.symbols.annotations(for: parameter).contains { $0.annotationFQName == "kotlin.internal.OnlyInputTypes" }
            } == true
        })
    }

    @Test func rangeOnlyReceiverAndWrongElementTypeAreRejected() throws {
        for source in [
            "fun bad(range: ClosedRange<Int>): Boolean = range.contains(null)",
            "fun <T, R> bad(range: R, value: T?): Boolean where T : Comparable<T>, R : ClosedRange<T> { return range.contains(value) }",
            "fun bad(range: IntRange, value: String?): Boolean = range.contains(value)",
            "fun bad(range: IntRange, value: String?): Boolean = value in range"
        ] {
            let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError, "\(source)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0009" })
        }
    }

    @Test func genericClosedAndOpenIterableReceiversResolveNullableExtensions() throws {
        let ctx = try semaContext(from: """
        fun <T, R> closed(range: R, element: T?): Boolean where T : Comparable<T>, R : ClosedRange<T>, R : Iterable<T> {
            return range.contains(element)
        }
        fun <T, R> open(range: R, element: T?): Boolean where T : Comparable<T>, R : OpenEndRange<T>, R : Iterable<T> {
            return element in range
        }
        fun test(range: IntRange): Boolean = closed(range, null)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var bindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "contains"
            else { continue }
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "contains"])
            #expect(sema.symbols.functionSignature(for: symbol.id)?.typeParameterSymbols.count == 2)
            bindings += 1
        }
        #expect(bindings == 2)
    }

    @Test func viableMemberStillShadowsExtension() throws {
        let ctx = try semaContext(from: """
        class Box {
            operator fun contains(value: Int?): Boolean = true
        }
        operator fun Box.contains(value: Int?): Boolean = false
        fun explicit(box: Box, value: Int?): Boolean = box.contains(value)
        fun implicit(box: Box, value: Int?): Boolean = value in box
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var bindings = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let binding = sema.bindings.callBinding(for: id),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "contains"
            else { continue }
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["Box", "contains"])
            bindings += 1
        }
        #expect(bindings == 2)
    }

    @Test func genericExtensionBodiesCallRangeMemberInsteadOfRecursing() throws {
        let ctx = try semaContext(from: "fun main() {}", includeStdlib: true, checkBundledBodies: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let declarations = sema.symbols.allSymbols().filter { symbol in
            symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "contains"]
                && sema.symbols.functionSignature(for: symbol.id)?.typeParameterSymbols.count == 2
        }
        #expect(declarations.count == 4)
        var memberCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  declarations.contains(where: { $0.declSite?.contains(range) == true }),
                  let binding = sema.bindings.callBinding(for: id),
                  ctx.interner.resolve(sema.symbols.symbol(binding.chosenCallee)?.name ?? ctx.interner.intern("")) == "contains"
            else { continue }
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let owner = try #require(sema.symbols.parentSymbol(for: symbol.id))
            let ownerName = try #require(sema.symbols.symbol(owner)).fqName.map(ctx.interner.resolve)
            #expect(ownerName == ["kotlin", "ranges", "ClosedRange"] || ownerName == ["kotlin", "ranges", "OpenEndRange"])
            #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
            #expect(symbol.flags.contains(.extensionMemberAlias) == false)
            #expect(sema.symbols.functionSignature(for: symbol.id)?.classTypeParameterCount == 1)
            memberCalls += 1
        }
        #expect(memberCalls == 4)
    }

    @Test func smartcastNullableLongGetsNarrowedKIRCopy() throws {
        let ctx = try kirContext(from: """
        fun consume(value: Long): Long = value
        fun check(value: Long?): Long {
            if (value != null) return consume(value)
            return 0L
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let function = try findKIRFunction(named: "check", in: module, interner: ctx.interner)
        let hasNarrowedCopy = function.body.contains { instruction in
            guard case let .copy(from, to) = instruction,
                  let sourceType = module.arena.exprType(from),
                  let targetType = module.arena.exprType(to)
            else { return false }
            return sourceType == sema.types.makeNullable(sema.types.longType)
                && targetType == sema.types.longType
        }
        #expect(hasNarrowedCopy)
    }
}

@Suite
struct IterableFilterFindBindingTests {
    @Test(arguments: [
        ("Set<Int>", "setOf(1, 2, 3)", "kotlin.collections.Iterable"),
        ("MutableSet<Int>", "mutableSetOf(1, 2, 3)", "kotlin.collections.Iterable"),
        ("Collection<Int>", "setOf(1, 2, 3)", "kotlin.collections.Iterable"),
        ("Iterable<Int>", "setOf(1, 2, 3).asIterable()", "kotlin.collections.Iterable"),
        ("Set<Int>", "mapOf(1 to 1, 2 to 2, 3 to 3).keys", "kotlin.collections.Iterable"),
        ("List<Int>", "listOf(1, 2, 3)", "kotlin.collections.List"),
    ])
    func receiversBindThroughKIR(receiverType: String, factory: String, owner: String) throws {
        let source = """
        fun probe(values: \(receiverType)) {
            val filtered: List<Int> = values.filterIndexed { i, v -> v > i }
            val found: Int? = values.find { it > 1 }
        }
        fun main() {
            \(factory).filterIndexed { i, v -> v > i }
            \(factory).find { it > 1 }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var callCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .memberCall(_, name, _, args, _) = ast.arena.expr(id),
                  ["filterIndexed", "find"].contains(ctx.interner.resolve(name)) else { continue }
            callCount += 1
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(sema.symbols.externalLinkName(for: callee) == nil)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(args[0].expr))
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: sema.types.makeNonNullable(receiver)),
                  let symbol = sema.symbols.symbol(receiverClass.classSymbol) else {
                Issue.record("Expected a nominal source extension receiver")
                continue
            }
            #expect(symbol.fqName.map(ctx.interner.resolve).joined(separator: ".") == owner)
        }
        #expect(callCount == 4)
    }
}

@Suite
struct IterableFactoryNamedArgumentTests {
    @Test(arguments: [
        "Iterable(iterator = { listOf(1).iterator() })",
        "Iterable({ listOf(1).iterator() })",
        "Iterable { listOf(1).iterator() }",
    ])
    func factoryResolvesToCanonicalSourceWithKotlinParameterName(expression: String) throws {
        let ctx = try semaContext(from: "fun probe(): Iterable<Int> = \(expression)", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == KnownCompilerNames(interner: ctx.interner).iterable
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = binding.chosenCallee
        let symbol = try #require(sema.symbols.symbol(chosen))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let file = try #require(sema.symbols.sourceFileID(for: chosen))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/Iterable.kt")
        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.flags.contains(.inlineFunction))
        #expect(sema.symbols.externalLinkName(for: chosen) == nil)
        #expect(signature.valueParameterAllowsNonLocalReturn == [false])
        #expect(signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) }
        } == ["iterator"])

        let declarations = sema.symbols.lookupAll(fqName: [
            "kotlin", "collections", "Iterable",
        ].map(ctx.interner.intern))
        #expect(declarations.filter { sema.symbols.symbol($0)?.kind == .function } == [chosen])
        #expect(declarations.filter { sema.symbols.symbol($0)?.kind == .interface }.count == 1)
    }
}

@Suite
struct IterableIteratorSourceMigrationTests {
    @Test func iteratorHasSourceDeclarationAndThrowingBridge() throws {
        let source = """
        fun probe(values: Iterable<Int>): Iterator<Int> = values.iterator()
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "Iterable", "iterator"].map(ctx.interner.intern)
        let member = try #require(sema.symbols.lookup(fqName: fqName))
        let info = try #require(sema.symbols.symbol(member))
        #expect(!info.flags.contains(.synthetic))
        #expect(info.flags.contains(.operatorFunction))
        let file = try #require(sema.symbols.sourceFileID(for: member))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/Iterable.kt")
        // KsSymbolName calls take their exception channel from RuntimeABI.
        let bridge = try #require(RuntimeABISpec.byName[runtimeABIName(.iterableIterator)])
        #expect(bridge.isThrowing)
    }
}

@Suite
struct IterableFlattenNestedVarianceInferenceTests {
    @Test
    func resolvesFlattenForNestedIterableSubtypes() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun flattenSets(): List<Int> = listOf(setOf(1)).flatten()
        fun flattenRanges(): List<Int> = listOf(1..3, 4..5).flatten()
        fun flattenSetValues(values: List<Set<Int>>): List<Int> = values.flatten()
        fun flattenRangeValues(values: List<IntRange>): List<Int> = values.flatten()
        fun flattenNestedLists(): List<Int> = listOf(listOf(1)).flatten()
        fun flattenTyped(values: Iterable<Iterable<Int>>): List<Int> = values.flatten()
        fun flattenDiscardedContext() {
            println(listOf(setOf(1)).flatten())
            println(listOf(1..3, 4..5).flatten())
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct IterableFilterNotNullVarianceTests {
    @Test
    func filterNotNullAcceptsNullableAndNonNullableListElementsWithoutExpectedType() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun main() {
            println(listOf(1, 2).filterNotNull())
            println(listOf(1, null).filterNotNull())
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected both List receivers to resolve with the precompiled stdlib: \(errors)")
    }
}

@Suite
struct IterableBoundedAccumulatorInferenceTests {
    @Test
    func receiverElementBoundPropagatesToLambdaAccumulator() throws {
        let ctx = try semaContext(from: """
        package fixture
        fun <S, T : S> Iterable<T>.aggregate(operation: (S, T) -> S): S = iterator().next()
        fun sum(values: List<Int>): Int = values.aggregate { acc, x -> acc + x }
        fun setSum(values: Set<Int>): Int = values.aggregate { acc, x -> acc + x }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

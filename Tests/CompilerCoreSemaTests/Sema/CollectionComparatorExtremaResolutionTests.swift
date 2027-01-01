@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionComparatorExtremaResolutionTests {
    @Test
    func retainedComparatorExtremaKeepResultsWithAndWithoutNominalComparator() throws {
        let present = try semaContext(from: """
            package kotlin
            fun interface Comparator<T> { fun compare(a: T, b: T): Int }
            fun max(xs: Sequence<Int>, cmp: Comparator<Int>): Int = xs.maxWith(cmp)
            fun min(xs: List<Int>, cmp: Comparator<Int>): Int? = xs.minWithOrNull(cmp)
            fun selected(xs: List<Int>, cmp: Comparator<String>): String = xs.maxOfWith(cmp) { it.toString() }
            fun selectedNullable(xs: List<Int>, cmp: Comparator<String>): String? = xs.minOfWithOrNull(cmp) { it.toString() }
            """, includeStdlib: false)
        let absent = try semaContext(from: """
            fun maximum(xs: Sequence<Int>): Int = xs.maxWith { a: Int, b: Int -> a - b }
            fun minimum(xs: List<Int>): Int? = xs.minWithOrNull { a: Int, b: Int -> a - b }
            fun selector(xs: List<Int>): Int = xs.maxOfWith({ a: Int, b: Int -> a - b }) { it + 1 }
            fun selectorNullable(xs: List<Int>): Int? = xs.minOfWithOrNull({ a: Int, b: Int -> a - b }) { it + 1 }
            """, includeStdlib: false)
        for (ctx, selectorsAreStrings) in [(present, true), (absent, false)] {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let names = Set(["maxWith", "minWithOrNull", "maxOfWith", "minOfWithOrNull"].map(ctx.interner.intern))
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                guard case let .memberCall(_, name, _, _, _) = ast.arena.exprs[index],
                      names.contains(name)
                else { return nil }
                return ExprID(rawValue: Int32(index))
            }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
            let selector = selectorsAreStrings ? sema.types.stringType : sema.types.intType
            #expect(calls.count == 4)
            #expect(calls.compactMap { sema.bindings.exprType(for: $0) } == [
                sema.types.intType, sema.types.makeNullable(sema.types.intType),
                selector, sema.types.makeNullable(selector),
            ])
        }
    }

    @Test
    func requiresApplicableComparatorOverload() throws {
        let cases: [(call: String, code: String)] = [
            ("listOf(1,2).maxWith(1)", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).minWith(1)", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).maxWithOrNull(1)", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).minWithOrNull(1)", "KSWIFTK-SEMA-0473"),
            ("listOf(1,2).maxWith()", "KSWIFTK-SEMA-0480"),
            ("listOf(1,2).minWith(1,2)", "KSWIFTK-SEMA-0002"),
            ("setOf(1,2).maxWith(1)", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).minWith(1)", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).maxWithOrNull(1)", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).minWithOrNull(1)", "KSWIFTK-SEMA-0473"),
            ("setOf(1,2).maxWith()", "KSWIFTK-SEMA-0480"),
            ("setOf(1,2).minWith(1,2)", "KSWIFTK-SEMA-0002"),
        ]
        let source = cases.enumerated().map { index, row in
            "fun invalid\(index)() = \(row.call)"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source,
            expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            guard case .memberCall = ast.arena.expr(id),
                  let range = ast.arena.exprRange(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user else { return nil }
            return (id, range)
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        try #require(calls.count == cases.count)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == cases.count)
        for (row, call) in zip(cases, calls) {
            let (id, range) = call
            #expect(range.end.offset - range.start.offset == row.call.utf8.count)
            #expect(errors.filter { $0.primaryRange == range }.map(\.code) == [row.code])
            #expect(sema.bindings.callBinding(for: id) == nil)
        }
    }

    @Test(arguments: ["List", "Set"])
    func selectsComparatorValueAndLexicalOverloads(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.maxWith(a: Int): String = "max:" + a
        fun \(receiver)<Int>.minWith(a: Int, b: Int): String = "min:" + (a+b)
        fun maximum(comparator: Comparator<Int>): Int = \(factory)(1,3,2).maxWith(comparator)
        fun minimum(comparator: Comparator<Int>): Int = \(factory)(1,3,2).minWith(comparator)
        fun maximumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).maxWithOrNull(comparator)
        fun minimumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).minWithOrNull(comparator)
        fun ownMax(): String = \(factory)(1,2).maxWith(7)
        fun ownMin(): String = \(factory)(1,2).minWith(2,3)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "maxWithOrNull", "minWith", "minWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: args.indices.map { ($0, $0) }))
            let expectedType: TypeID
            if symbol.fqName.first == ctx.interner.intern("probe") {
                expectedType = sema.types.stringType
            } else {
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                expectedType = ctx.interner.resolve(name).hasSuffix("OrNull")
                    ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
            }
            #expect(sema.bindings.exprType(for: id) == expectedType)
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxWith", "kotlin.collections.maxWithOrNull",
            "kotlin.collections.minWith", "kotlin.collections.minWithOrNull",
            "probe.maxWith", "probe.minWith",
        ])
    }

    @Test
    func sequenceComparatorUnusualArityUsesDeclaredApplicability() throws {
        let ctx = try semaContext(from: """
        package probe
        fun Sequence<Int>.maxWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.maxWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun own(values: Sequence<Int>) {
            val a: String = values.maxWith(1) { it.toString() }
            val b: String = values.minWith(2) { it.toString() }
            val c: String = values.maxWithOrNull(3) { it.toString() }
            val d: String = values.minWithOrNull(4) { it.toString() }
        }
        fun intComparator(c: Comparator<Int>): Comparator<Int> = c
        fun textComparator(c: Comparator<String>): Comparator<String> = c
        fun doubleComparator(c: Comparator<Double>): Comparator<Double> = c
        fun Sequence<Int>.maxWith(c: Comparator<String>): String = "own max"
        fun Sequence<Int>.minWith(c: Comparator<String>): String = "own min"
        fun Sequence<Int>.maxWithOrNull(c: Comparator<String>): String = "own max?"
        fun Sequence<Int>.minWithOrNull(c: Comparator<String>): String = "own min?"
        fun standard(standardValues: Sequence<Int>, comparator: Comparator<Int>) {
            val a: Int = standardValues.maxWith(intComparator(comparator))
            val b: Int = standardValues.minWith(intComparator(comparator))
            val c: Int? = standardValues.maxWithOrNull(intComparator(comparator))
            val d: Int? = standardValues.minWithOrNull(intComparator(comparator))
        }
        fun typed(typedValues: Sequence<Int>, comparator: Comparator<String>) {
            val a: String = typedValues.maxWith(textComparator(comparator))
            val b: String = typedValues.minWith(textComparator(comparator))
            val c: String = typedValues.maxWithOrNull(textComparator(comparator))
            val d: String = typedValues.minWithOrNull(textComparator(comparator))
        }
        fun badTypes(badValues: Sequence<Int>, comparator: Comparator<Double>) {
            badValues.maxWith(doubleComparator(comparator))
            badValues.minWith(doubleComparator(comparator))
            badValues.maxWithOrNull(doubleComparator(comparator))
            badValues.minWithOrNull(doubleComparator(comparator))
        }
        fun bad(badValues: Sequence<Int>) {
            badValues.maxWith()
            badValues.minWith(1, 2, 3)
            badValues.maxWithOrNull()
            badValues.minWithOrNull(1, 2, 3)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "minWith", "maxWithOrNull", "minWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                let expectedCode: String
                switch arguments.count {
                case 0: expectedCode = "KSWIFTK-SEMA-0480" // Missing required parameter.
                case 1: expectedCode = "KSWIFTK-SEMA-0473" // Incompatible Comparator.
                case 3: expectedCode = "KSWIFTK-SEMA-0002" // Extra arguments.
                default:
                    Issue.record("Unexpected invalid-call shape at \(range)")
                    continue
                }
                #expect(ctx.errorDiagnostics.filter { $0.primaryRange == range }.map(\.code) == [expectedCode])
                #expect(sema.bindings.callBinding(for: id) == nil)
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: arguments.indices.map { ($0, $0) }))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "standardValues" {
                let returnType = ctx.interner.resolve(name).hasSuffix("OrNull")
                    ? sema.types.makeNullable(sema.types.intType)
                    : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == returnType)
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            } else {
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            }
        }
        #expect(targets.sorted() == [
            "kotlin.sequences.maxWith", "kotlin.sequences.maxWithOrNull",
            "kotlin.sequences.minWith", "kotlin.sequences.minWithOrNull",
            "probe.maxWith", "probe.maxWith", "probe.maxWithOrNull", "probe.maxWithOrNull",
            "probe.minWith", "probe.minWith", "probe.minWithOrNull", "probe.minWithOrNull",
        ])
        #expect(invalidRanges.count == 8)
        #expect(ctx.errorDiagnostics.count == invalidRanges.count)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
    }

}

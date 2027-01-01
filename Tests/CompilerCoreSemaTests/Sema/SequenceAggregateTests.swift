@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// KUU-597: Sequence aggregate source binding must not select a monomorphic
/// overload for a receiver with a different element type.
@Suite
struct SequenceAggregateReceiverTypeTests {
    @Test
    func unrelatedSequenceNameDoesNotEnableTerminalFallback() throws {
        _ = try semaContext(from: """
        package shadows
        class Sequence<T>(val item: T)
        fun invalid(s: Sequence<Int>): Int = s.first()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "first")], includeStdlib: false)
    }

    @Test
    func unrelatedSequenceNameUsesDeclaredMemberAndCanonicalSequenceStillResolves() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Sequence<T>(val item: T) {
            fun first(): String = "own"
        }
        fun kotlin.sequences.Sequence<Int>.first(): Int = 7
        fun probe(s: Sequence<Int>): String = s.first()
        fun genuine(s: kotlin.sequences.Sequence<Int>): Int = s.first()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let own = ["shadows", "Sequence", "first"].map(ctx.interner.intern)
        let extensionName = ["shadows", "first"].map(ctx.interner.intern)
        let selected = sema.bindings.callBindings.values.compactMap { sema.symbols.symbol($0.chosenCallee)?.fqName }
        #expect(selected.contains(own))
        #expect(selected.contains(extensionName))
    }


    @Test
    func sequenceFirstPredicateInfersIntFromDeclaredOverload() throws {
        let ctx = try semaContext(from: """
        fun implicit(values: Sequence<Int>): Int = values.first { it > 2 }
        fun explicit(values: Sequence<Int>): Int = values.first { value -> value > 2 }
        fun nullable(values: Sequence<Int>): Int? = values.firstOrNull { it > 2 }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
    /// KUU-1413: sum()/average() remain rejected for element types that have
    /// no numeric Sequence overload (e.g. String, generic T), matching
    /// kotlinc's unresolved-reference diagnostics.
    @Test
    func nonNumericSequenceAggregatesProduceDiagnostics() throws {
        let source = """
        fun stringSum(values: Sequence<String>): Int = values.sum()
        fun stringAverage(values: Sequence<String>): Double = values.average()
        fun badSumOfSelector(values: Sequence<String>): String = values.sumOf { it }
        fun erasedSum(values: Sequence<Any>) = values.sum()
        fun nullableSum(values: Sequence<Any?>) = values.sum()
        fun erasedAverage(values: Sequence<Any>) = values.average()
        fun nullableAverage(values: Sequence<Any?>) = values.average()
        fun unsignedAverage(values: Sequence<UInt>) = values.average()
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)

        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0024")
        #expect(
            diagnostics.count == 8,
            "Expected one unresolved aggregate diagnostic per unsupported call, got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = memberCalls(
            named: ["sum", "average", "sumOf"],
            in: ast,
            interner: ctx.interner,
            userFileID: userFileID
        )
        #expect(calls.count == 8, "Expected eight user Sequence aggregate calls, got \(calls)")
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
    }

    @Test
    func intSequenceAggregatesKeepTheirSourceBindings() throws {
        let source = """
        fun intSum(values: Sequence<Int>): Int = values.sum()
        fun intAverage(values: Sequence<Int>): Double = values.average()
        fun safeSum(values: Sequence<Int>?): Int? = values?.sum()
        fun safeAverage(values: Sequence<Int>?): Double? = values?.average()
        fun ownAggregates(values: Sequence<Int>): String {
            fun Sequence<Int>.sum(): String = "ownSum"
            fun Sequence<Int>.average(): String = "ownAverage"
            return values.sum() + values.average()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected Int Sequence aggregates to resolve, got \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = memberCalls(
            named: ["sum", "average"],
            in: ast,
            interner: ctx.interner,
            userFileID: userFileID
        )
        #expect(calls.count == 6, "Expected six user Sequence aggregate calls, got \(calls)")

        for (index, callID) in calls.enumerated() {
            if index >= 4 {
                let binding = try #require(sema.bindings.callBinding(for: callID))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(symbol.flags.contains(.localFunction))
                #expect(sema.bindings.exprType(for: callID) == sema.types.stringType)
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: callID))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)

            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let name = try #require(memberCallName(callID, in: ast, interner: ctx.interner))
            let returnType = name == "sum" ? sema.types.intType : sema.types.doubleType
            #expect(signature.returnType == returnType)
            #expect(sema.bindings.exprType(for: callID) == (index < 2
                ? returnType
                : sema.types.makeNullable(returnType)))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver),
                  let firstArgument = receiverClass.args.first
            else {
                Issue.record("Expected a concrete Sequence receiver on the selected aggregate overload.")
                continue
            }
            let receiverElement: TypeID? = switch firstArgument {
            case let .invariant(type), let .out(type), let .in(type): type
            case .star: nil
            }
            #expect(receiverElement == sema.types.intType)
        }
    }

    /// KSP-1359: every monomorphic Sequence sum() overload and the three
    /// sumOf selector-return-type overloads resolve to bundled Kotlin source
    /// declarations, each with its declared return type.
    @Test
    func sequenceSumFamilyBindsSourceOverloadsWithDeclaredReturnTypes() throws {
        let source = """
        fun byteSum(values: Sequence<Byte>): Int = values.sum()
        fun shortSum(values: Sequence<Short>): Int = values.sum()
        fun doubleSum(values: Sequence<Double>): Double = values.sum()
        fun floatSum(values: Sequence<Float>): Float = values.sum()
        fun longSum(values: Sequence<Long>): Long = values.sum()
        fun ubyteSum(values: Sequence<UByte>): UInt = values.sum()
        fun ushortSum(values: Sequence<UShort>): UInt = values.sum()
        fun uintSum(values: Sequence<UInt>): UInt = values.sum()
        fun ulongSum(values: Sequence<ULong>): ULong = values.sum()
        fun sumOfLong(values: Sequence<String>): Long = values.sumOf { it.length.toLong() }
        fun sumOfUInt(values: Sequence<String>): UInt = values.sumOf { it.length.toUInt() }
        fun sumOfULong(values: Sequence<String>): ULong = values.sumOf { it.length.toULong() }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected the Sequence sum-family to resolve, got \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileID = try #require(ctx.sourceManager.fileIDs().first {
            ctx.sourceManager.origin(of: $0) == .user
        })
        let calls = memberCalls(
            named: ["sum", "sumOf"],
            in: ast,
            interner: ctx.interner,
            userFileID: userFileID
        )
        #expect(calls.count == 12, "Expected twelve user Sequence sum-family calls, got \(calls)")

        let expectedReturns: [TypeID] = [
            sema.types.intType,
            sema.types.intType,
            sema.types.doubleType,
            sema.types.floatType,
            sema.types.longType,
            sema.types.uintType,
            sema.types.uintType,
            sema.types.uintType,
            sema.types.ulongType,
            sema.types.longType,
            sema.types.uintType,
            sema.types.ulongType
        ]
        for (callID, expectedReturn) in zip(calls, expectedReturns) {
            let binding = try #require(sema.bindings.callBinding(for: callID))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)

            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == expectedReturn)
        }
    }

    /// KUU-1413: every monomorphic Sequence average() overload resolves to a
    /// bundled Kotlin source declaration with the stdlib's declared Double
    /// return type.
    @Test
    func sequenceAverageFamilyBindsSourceOverloadsWithDoubleReturnType() throws {
        let source = """
        fun byteAverage(values: Sequence<Byte>): Double = values.average()
        fun shortAverage(values: Sequence<Short>): Double = values.average()
        fun intAverage(values: Sequence<Int>): Double = values.average()
        fun longAverage(values: Sequence<Long>): Double = values.average()
        fun floatAverage(values: Sequence<Float>): Double = values.average()
        fun doubleAverage(values: Sequence<Double>): Double = values.average()
        """
        let aliasSource = """
        import kotlin.sequences.average as sequenceAverage

        fun aliasedAverage(values: Sequence<Int>): Double = values.sequenceAverage()
        """
        let ctx = try semaContext(from: [source, aliasSource], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Expected the Sequence average-family to resolve, got \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFileIDs = ctx.sourceManager.fileIDs().filter {
            ctx.sourceManager.origin(of: $0) == .user
        }
        #expect(userFileIDs.count == 2)
        let calls = userFileIDs.flatMap { userFileID in
            memberCalls(
                named: ["average", "sequenceAverage"],
                in: ast,
                interner: ctx.interner,
                userFileID: userFileID
            )
        }
        #expect(calls.count == 7, "Expected seven user Sequence average calls, got \(calls)")

        for callID in calls {
            let binding = try #require(sema.bindings.callBinding(for: callID))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "average"])

            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.returnType == sema.types.doubleType)
        }
    }
}

private func memberCalls(
    named names: Set<String>,
    in ast: ASTModule,
    interner: StringInterner,
    userFileID: FileID
) -> [ExprID] {
    ast.arena.exprs.indices.compactMap { index in
        let id = ExprID(rawValue: Int32(index))
        guard let name = memberCallName(id, in: ast, interner: interner),
              names.contains(name),
              let range = ast.arena.exprRange(id),
              range.start.file == userFileID
        else {
            return nil
        }
        return id
    }
}

private func memberCallName(_ id: ExprID, in ast: ASTModule, interner: StringInterner) -> String? {
    switch ast.arena.expr(id) {
    case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
        return interner.resolve(callee)
    default:
        return nil
    }
}

@Suite
struct SequenceMemberAvailabilityTests {
    @Test
    func unavailableMembersAndZipArgumentsAreRejected() throws {
        let expressions = [
            "sequenceOf(1, 2, 3).takeLast(2).toList()",
            "sequenceOf(1, 2, 3).takeLastWhile { it > 1 }.toList()",
            "sequenceOf(1, 2, 3).reversed().toList()",
            "sequenceOf(1, 2, 3).zip(listOf(\"a\", \"b\")).toList()",
            "sequenceOf(1, 2, 3).zip(arrayOf(\"a\", \"b\")).toList()",
            "s.takeLast(2)",
            "s.takeLastWhile { it > 1 }",
            "s.reversed()",
            "s.zip(other)",
            "s.zip(arrayOf(\"a\", \"b\")) { a, b -> b }",
            "s.zip(other) { a, b -> b }",
            "s.zip(nullable)",
            "s?.reversed()",
            // KUU-3480: the drop-last family is absent from kotlin.sequences
            // too — kotlinc 2.4.20 reports the same unresolved reference
            // diagnostics, so these must stay rejected alongside takeLast.
            "sequenceOf(1, 2, 3).dropLast(2).toList()",
            "sequenceOf(1, 2, 3).dropLastWhile { it > 1 }.toList()",
            "s.dropLast(2)",
            "s.dropLastWhile { it > 1 }",
            // KUU-1413: kotlin.sequences has no reduceRight family — kotlinc
            // rejects all four as unresolved references on a Sequence.
            "sequenceOf(1, 2, 3).reduceRight { a, b -> a - b }",
            "sequenceOf(1, 2, 3).reduceRightOrNull { a, b -> a - b }",
            "sequenceOf(1, 2, 3).reduceRightIndexed { i, a, b -> a - b - i }",
            "sequenceOf(1, 2, 3).reduceRightIndexedOrNull { i, a, b -> a - b - i }",
            "s.reduceRight { a, b -> a - b }",
            "s.reduceRightOrNull { a, b -> a - b }",
            "s.reduceRightIndexed { i, a, b -> a - b - i }",
            "s.reduceRightIndexedOrNull { i, a, b -> a - b - i }",
            // KUU-1846: these are Iterable/Set operations, not Sequence
            // operations. kotlinc rejects both Sequence and Iterable arguments.
            "sequenceOf(1, 2, 3).union(sequenceOf(2, 3, 4))",
            "s.union(other)",
            "s.union(listOf(1, 2))",
            "s.subtract(other)",
            "s.subtract(listOf(1, 2))",
            "s.subtract(sequenceOf(1, 2))",
            "s.intersect(other)",
            "s.intersect(listOf(1, 2))",
            "s.intersect(sequenceOf(1, 2))",
            // Sequence.toMap accepts Pair elements or a destination map; it
            // does not accept a transform lambda (use associate instead).
            "sequenceOf(1, 2, 3).toMap { it to it }",
        ]
        let sources = expressions.enumerated().map { index, expression in
            """
            package rejected\(index)
            fun probe(s: Sequence<Int>, other: Iterable<String>, nullable: Sequence<String>?) {
                \(expression)
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected rejection of \(expressions[index])")
                #expect(
                    errors.contains { $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-0003"
                        || $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected member/overload diagnostic for \(expressions[index]), got \(errors)"
                )
            }
        }
    }

    @Test
    func validSequenceAndEagerCollectionOperationsRemainAvailable() throws {
        let source = """
        fun probe(s: Sequence<Int>, other: Sequence<String>, list: List<Int>) {
            val pairs: Sequence<Pair<Int, String>> = s.zip(other)
            val transformed: Sequence<String> = s.zip(other) { a, b -> b }
            val chained = sequenceOf(1, 2, 3).zip(sequenceOf("a", "b")).toList()
            val shuffled: Sequence<Int> = s.shuffled()
            val descending: Sequence<Int> = s.sortedDescending()
            val tail: List<Int> = list.takeLast(2)
            val suffix: List<Int> = list.takeLastWhile { it > 1 }
            val reverse: List<Int> = list.reversed()
            val eagerTail = s.toList().takeLast(2)
            val eagerSuffix = s.toList().takeLastWhile { it > 1 }
            val eagerDrop = s.toList().dropLast(2)
            val eagerReverse = s.toList().reversed()
            // KUU-1413: the one-pass reduce family stays available on Sequence;
            // only the right-fold variants were removed.
            val reduced: Int = s.reduce { acc, v -> acc + v }
            val reducedOrNull: Int? = s.reduceOrNull { acc, v -> acc + v }
            val reducedIndexed: Int = s.reduceIndexed { i, acc, v -> acc + v + i }
            val reducedIndexedOrNull: Int? = s.reduceIndexedOrNull { i, acc, v -> acc + v + i }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected valid calls: \(errors)")
    }

    @Test
    func userDefinedSequenceExtensionsRemainAvailable() throws {
        let source = """
        fun Sequence<Int>.takeLast(n: Int): List<Int> = listOf(n)
        fun Sequence<Int>.takeLastWhile(predicate: (Int) -> Boolean): List<Int> = listOf(1)
        fun Sequence<Int>.reversed(): Sequence<Int> = this
        fun Sequence<Int>.zip(other: Iterable<String>): Int = 7
        fun probe(s: Sequence<Int>) {
            val tail: List<Int> = s.takeLast(2)
            val suffix: List<Int> = s.takeLastWhile { it > 1 }
            val reverse: Sequence<Int> = s.reversed()
            val zipped: Int = s.zip(listOf("a"))
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected user extensions: \(errors)")
    }
}

@Suite
struct SequenceNaturalSortResolutionTests {
    @Test
    func sourceSortDeclarationsAndLexicalExtensionsUseNormalResolution() throws {
        let ctx = try semaContext(from: """
        fun normal(values: Sequence<Int>): Sequence<Int> = values.sorted()
        fun descending(values: Sequence<Int>): Sequence<Int> = values.sortedDescending()
        fun local(): String {
            fun Sequence<Int>.sorted(): String = "local"
            return sequenceOf(1, 2).sorted()
        }
        fun localDescending(): String {
            fun Sequence<Int>.sortedDescending(): String = "local"
            return sequenceOf(1, 2).sortedDescending()
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty)
        var bundledCalls = 0
        var userCalls = 0
        for name in ["sorted", "sortedDescending"] {
            let ids = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            #expect(ids.count == 2)
            for id in ids {
                let binding = try #require(sema.bindings.callBinding(for: id))
                let callee = binding.chosenCallee
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                #expect(!sema.symbols.isSyntheticStubSymbol(callee))
                let symbol = try #require(sema.symbols.symbol(callee))
                let candidateFile = sema.symbols.sourceFileID(for: callee) ?? symbol.declSite?.start.file
                let file = try #require(candidateFile)
                if ctx.sourceManager.origin(of: file) == .user {
                    userCalls += 1
                } else {
                    bundledCalls += 1
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", name])
                }
            }
        }
        #expect(bundledCalls == 2)
        #expect(userCalls == 2)
    }

    @Test
    func rejectsNonComparableElementsAndInvalidNaturalSortArguments() throws {
        let ctx = try semaContext(from: """
        class NotComparable
        fun bad(values: Sequence<NotComparable>) = values.sorted()
        fun badLabel(values: Sequence<Int>) = values.sortedDescending(other = 1)
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-BOUND", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
        ], includeStdlib: true)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-BOUND" }.count == 1)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0002" }.count == 1)
    }
}

extension SequenceAggregateReceiverTypeTests {
    @Test(arguments: ["Sequence", "Set", "Collection", "MutableCollection", "MutableSet", "Bag", "List", "MutableList", "ListBag"], ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"])
    func typedReductionValuesRequireApplicableCallback(receiver: String, member: String) throws {
        let indexed = member.contains("Indexed")
        let params = indexed ? "Int,Int,Int" : "Int,Int"
        let wrongParams = indexed ? "String,Int,Int" : "String,Int"
        let declaration = switch receiver {
        case "Bag": "interface Bag<T> : Collection<T>"
        case "ListBag": "interface ListBag<T> : List<T>"
        default: ""
        }
        for (index, transform) in ["(\(wrongParams))->Int", "(\(params))->String"].enumerated() {
            let extra = receiver != "Sequence" && index == 0
                ? """
                fun wrongBound(xs: \(receiver)<String>) = xs.\(member)<Int,String> { \(indexed ? "_, acc, _" : "acc, _") -> acc }
                fun wrongArity(xs: \(receiver)<String>) = xs.\(member)<Any,String,Int> { \(indexed ? "_, acc, _" : "acc, _") -> acc }
                """
                : ""
            let ctx = try semaContext(from: """
                \(declaration)
                fun invalid(xs: \(receiver)<Int>, f:\(transform)) = xs.\(member)(f)
                \(extra)
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
            if !extra.isEmpty {
                let ast = try #require(ctx.ast)
                let sema = try #require(ctx.sema)
                let candidates = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
                    guard case let .memberCall(_, callee, types, _, _) = expression else { return false }
                    return ctx.interner.resolve(callee) == member && !types.isEmpty
                }
                #expect(candidates.count == 2)
                for id in candidates {
                    let range = try #require(ast.arena.exprRange(id))
                    #expect(sema.bindings.callBinding(for: id) == nil)
                    #expect(ctx.errorDiagnostics.contains { error in
                        error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                    })
                }
            }
        }
    }

    @Test(arguments: ["Sequence", "Set", "Collection", "MutableCollection", "MutableSet", "Bag", "List", "MutableList", "ListBag"], ["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"])
    func typedReductionValuesPreserveAccumulatorAndLexicalSelection(receiver: String, member: String) throws {
        let indexed = member.contains("Indexed")
        let nullable = member.hasSuffix("OrNull")
        let params = indexed ? "Int,Int,Int" : "Int,Int"
        let wrongParams = indexed ? "String,Int,Int" : "String,Int"
        let wideParams = indexed ? "Int,Any,Int" : "Any,Int"
        let invoke = indexed ? #"f("abc",1,2)"# : #"f("abc",2)"#
        let suffix = nullable ? "?" : ""
        let declaration = switch receiver {
        case "Bag": "interface Bag<T> : Collection<T>"
        case "ListBag": "interface ListBag<T> : List<T>"
        default: ""
        }
        let callback = indexed ? "i, acc, item -> if (item == \"\") acc else i" : "acc, item -> if (item == \"\") acc else 42"
        var extra = receiver != "Sequence"
            ? "fun explicit(xs: \(receiver)<String>): Any\(suffix) = xs.\(member)<Any,String> { \(callback) }"
            : ""
        if receiver == "List" {
            extra += "\nfun iterableExplicit(xs: Iterable<String>): Any\(suffix) = xs.\(member)<Any,String> { \(callback) }"
        }
        if receiver == "Collection" {
            extra += "\nfun safeExplicit(xs: Collection<String>?): Any? = xs?.\(member)<Any,String> { \(callback) }"
        }
        if receiver == "Set" {
            let operation = indexed ? "(Int,S,T)->S" : "(S,T)->S"
            extra += """
                \nfun ownExplicit(xs: Set<String>): String {
                    fun <S,T:S> Set<T>.\(member)(operation: \(operation)): String = "local"
                    return xs.\(member)<Any,String> { \(callback) }
                }
                """
        }
        let ctx = try semaContext(from: """
            package probe
            \(declaration)
            fun \(receiver)<Int>.\(member)(f:(\(wrongParams))->Int):String = "own:" + \(invoke)
            fun a(xs:\(receiver)<Int>, f:(\(params))->Int):Int\(suffix) = xs.\(member)(f)
            fun b(xs:\(receiver)<Int>, f:(\(wrongParams))->Int):String = xs.\(member)(f)
            fun c(xs:\(receiver)<Int>, f:(\(wideParams))->Any) = xs.\(member)(f)
            \(extra)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == member
            default: return false
            }
        }
        var targets: [String] = []
        var resultTypes: [TypeID] = []
        var explicitCalls = 0
        var explicitLexicalCalls = 0
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let result = try #require(sema.bindings.exprType(for: call))
            let isExplicit: Bool
            let isSafe: Bool
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, types, _, _): (isExplicit, isSafe) = (!types.isEmpty, false)
            case let .safeMemberCall(_, _, types, _, _): (isExplicit, isSafe) = (!types.isEmpty, true)
            default: continue
            }
            if isExplicit {
                #expect(binding.substitutedTypeArguments == [sema.types.anyType, sema.types.stringType])
                #expect(binding.parameterMapping == [0: 0])
                if symbol.flags.contains(.localFunction) {
                    #expect(result == sema.types.stringType)
                    explicitLexicalCalls += 1
                } else {
                    #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", member])
                    #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                    #expect(result == (nullable || isSafe ? sema.types.nullableAnyType : sema.types.anyType))
                    explicitCalls += 1
                }
                continue
            }
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            resultTypes.append(result)
        }
        #expect(explicitCalls == (receiver == "Sequence" ? 0 : (receiver == "List" || receiver == "Collection" ? 2 : 1)))
        #expect(explicitLexicalCalls == (receiver == "Set" ? 1 : 0))
        let owner = receiver == "Sequence" ? "kotlin.sequences" : "kotlin.collections"
        #expect(targets.sorted() == ["\(owner).\(member)", "\(owner).\(member)", "probe.\(member)"])
        #expect(resultTypes.contains(nullable ? sema.types.nullableAnyType : sema.types.anyType))
    }
}

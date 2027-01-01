@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionConstructorProvenanceIdentityTests {
    @Test
    func userArrayListNamesDoNotMarkSourceObjectsAsRuntimeLists() throws {
        let ctx = try kirContext(from: """
        package sample
        open class ArrayList {
            open fun iterator(): String = "ordinary-arrayList"
        }
        open class Renamed {
            open fun iterator(): String = "ordinary-renamed"
        }
        fun userArrayList(): String = ArrayList().iterator()
        fun control(): String = Renamed().iterator()
        fun ArrayList(marker: Int): Renamed = Renamed()
        fun userFactory(): String = ArrayList(7).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let ctor = try #require(sema.symbols.lookup(
            fqName: ["sample", "ArrayList", "<init>"].map(ctx.interner.intern)
        ))
        let factory = try #require(sema.symbols.lookupAll(
            fqName: ["sample", "ArrayList"].map(ctx.interner.intern)
        ).first(where: { sema.symbols.symbol($0)?.kind == .function }))
        let originalIterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "ArrayList", "iterator"].map(ctx.interner.intern)
        ))
        let renamedIterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Renamed", "iterator"].map(ctx.interner.intern)
        ))

        func checkOrdinaryCalls() throws {
            for (caller, selected, iterator) in [
                ("userArrayList", ctor, originalIterator),
                ("userFactory", factory, renamedIterator),
            ] {
                let f = try findKIRFunction(named: caller, in: module, interner: ctx.interner)
                #expect(f.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selected
                })
                #expect(f.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkOrdinaryCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkOrdinaryCalls()
    }
}

@Suite
struct CollectionFactoryProvenanceIdentityTests {
    @Test
    func ordinaryFactoryNamesDoNotTagUserObjectsAsRuntimeCollections() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary"
        }
        fun listOf(value: Int): Fake = Fake()
        fun mutableListOf(value: Int): Fake = Fake()
        fun arrayListOf(value: Int): Fake = Fake()
        fun emptyList(): Fake = Fake()
        fun setOf(value: Int): Fake = Fake()
        fun mutableSetOf(value: Int): Fake = Fake()
        fun renamedFactory(value: Int): Fake = Fake()
        fun userList(): String = listOf(7).iterator()
        fun userMutableList(): String = mutableListOf(7).iterator()
        fun userArrayList(): String = arrayListOf(7).iterator()
        fun userEmptyList(): String = emptyList().iterator()
        fun userSet(): String = setOf(7).iterator()
        fun userMutableSet(): String = mutableSetOf(7).iterator()
        fun control(): String = renamedFactory(7).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userList", "listOf"), ("userMutableList", "mutableListOf"),
            ("userArrayList", "arrayListOf"), ("userEmptyList", "emptyList"),
            ("userSet", "setOf"), ("userMutableSet", "mutableSetOf"),
            ("control", "renamedFactory"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}

@Suite
struct CollectionOperationProvenanceIdentityTests {
    @Test
    func selectedOrdinaryNominalResultDoesNotAcquireCollectionProvenance() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Fake {
            open fun iterator(): String = "ordinary-fake"
        }
        fun map(xs: List<Int>): Fake = Fake()
        fun filter(xs: List<Int>): Fake = Fake()
        fun take(xs: List<Int>): Fake = Fake()
        fun renamed(xs: List<Int>): Fake = Fake()
        fun userMap(xs: List<Int>): String = map(xs).iterator()
        fun userFilter(xs: List<Int>): String = filter(xs).iterator()
        fun userTake(xs: List<Int>): String = take(xs).iterator()
        fun control(xs: List<Int>): String = renamed(xs).iterator()
        fun List<Int>?.take(marker: Int): Fake = Fake()
        fun userExt(xs: List<Int>?): String = xs.take(7).iterator()
        fun drop(xs: List<Int>): Fake = Fake()
        fun reversed(xs: List<Int>): Fake = Fake()
        fun distinct(xs: List<Int>): Fake = Fake()
        fun userDrop(xs: List<Int>): String = drop(xs).iterator()
        fun userReversed(xs: List<Int>): String = reversed(xs).iterator()
        fun userDistinct(xs: List<Int>): String = distinct(xs).iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userTake", "take"), ("userExt", "take"),
            ("userDrop", "drop"), ("userReversed", "reversed"), ("userDistinct", "distinct"),
            ("userMap", "map"), ("userFilter", "filter"), ("control", "renamed"),
        ]

        func selectedOperation(in name: String, operation: String) throws -> SymbolID {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let candidates = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol, sema.symbols.symbol(symbol)?.fqName
                          == ["sample", operation].map(ctx.interner.intern)
                else { return nil }
                return symbol
            }
            let selected = try #require(candidates.first)
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == iterator && args.isEmpty
            })
            return selected
        }

        let before = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let after = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        #expect(after == before)
    }
}

@Suite
struct MapFactoryProvenanceIdentityTests {
    @Test
    func ordinaryMapFactoryNamesDoNotPoisonChainedUserMethodResults() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun mapOf(marker: Int): Fake = Fake()
        fun mutableMapOf(marker: Int): Fake = Fake()
        fun otherFactory(marker: Int): Fake = Fake()
        fun userMap(): String = mapOf(1).toList().iterator()
        fun userMutableMap(): String = mutableMapOf(2).toList().iterator()
        fun control(): String = otherFactory(3).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userMap", "mapOf"), ("userMutableMap", "mutableMapOf"),
            ("control", "otherFactory"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == toList && args.isEmpty
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}

@Suite
struct MapOperationProvenanceIdentityTests {
    @Test
    func selectedOrdinaryNominalResultDoesNotAcquireMapProvenance() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun groupBy(xs: List<Int>): Fake = Fake()
        fun associateBy(xs: List<Int>): Fake = Fake()
        fun associateWith(xs: List<Int>): Fake = Fake()
        fun associate(xs: List<Int>): Fake = Fake()
        fun renamed(xs: List<Int>): Fake = Fake()
        fun userGroup(xs: List<Int>): String = groupBy(xs).toList().iterator()
        fun userAssociateBy(xs: List<Int>): String = associateBy(xs).toList().iterator()
        fun userAssociateWith(xs: List<Int>): String = associateWith(xs).toList().iterator()
        fun userAssociate(xs: List<Int>): String = associate(xs).toList().iterator()
        fun control(xs: List<Int>): String = renamed(xs).toList().iterator()
        fun List<Int>?.groupBy(marker: Int): Fake = Fake()
        fun userExt(xs: List<Int>?): String = xs.groupBy(7).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userGroup", "groupBy"), ("userExt", "groupBy"),
            ("userAssociateBy", "associateBy"), ("userAssociateWith", "associateWith"),
            ("userAssociate", "associate"), ("control", "renamed"),
        ]

        func selectedOperation(in name: String, operation: String) throws -> SymbolID {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            let candidates = function.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol, sema.symbols.symbol(symbol)?.fqName
                          == ["sample", operation].map(ctx.interner.intern)
                else { return nil }
                return symbol
            }
            let selected = try #require(candidates.first)
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == toList && args.isEmpty
            })
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                return symbol == iterator && args.isEmpty
            })
            return selected
        }

        let before = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let after = try cases.map { try selectedOperation(in: $0.0, operation: $0.1) }
        #expect(after == before)
    }
}

@Suite
struct SortedMapFactoryProvenanceIdentityTests {
    @Test
    func selectedUserSortedMapFactoriesDoNotPoisonChainedMethodResults() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun TreeMap(marker: Int): Fake = Fake()
        fun sortedMapOf(marker: Int): Fake = Fake()
        fun renamed(marker: Int): Fake = Fake()
        fun userTree(): String = TreeMap(1).toList().iterator()
        fun userSorted(): String = sortedMapOf(2).toList().iterator()
        fun control(): String = renamed(3).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userTree", "TreeMap"), ("userSorted", "sortedMapOf"),
            ("control", "renamed"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == toList && args.isEmpty
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}

@Suite
struct SequenceTextProducerProvenanceIdentityTests {
    @Test
    func ordinaryTextProducerNamesDoNotPoisonChainedUserMethodResults() throws {
        let ctx = try kirContext(from: """
        package sample
        open class Result {
            open fun iterator(): String = "ordinary-result"
        }
        open class Fake {
            open fun toList(): Result = Result()
        }
        fun lineSequence(marker: Int): Fake = Fake()
        fun splitToSequence(marker: Int): Fake = Fake()
        fun renamed(marker: Int): Fake = Fake()
        fun userLine(): String = lineSequence(1).toList().iterator()
        fun userSplit(): String = splitToSequence(2).toList().iterator()
        fun control(): String = renamed(3).toList().iterator()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let iterator = try #require(sema.symbols.lookup(
            fqName: ["sample", "Result", "iterator"].map(ctx.interner.intern)
        ))
        let toList = try #require(sema.symbols.lookup(
            fqName: ["sample", "Fake", "toList"].map(ctx.interner.intern)
        ))
        let cases = [
            ("userLine", "lineSequence"), ("userSplit", "splitToSequence"),
            ("control", "renamed"),
        ]

        func checkSourceCalls() throws {
            for (name, factory) in cases {
                let selectedFactory = try #require(sema.symbols.lookup(
                    fqName: ["sample", factory].map(ctx.interner.intern)
                ))
                let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                    return symbol == selectedFactory
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == toList && args.isEmpty
                })
                #expect(function.body.contains { instruction in
                    guard case let .virtualCall(symbol, _, _, args, _, _, _, _) = instruction else { return false }
                    return symbol == iterator && args.isEmpty
                })
            }
        }

        try checkSourceCalls()
        try CollectionLiteralLoweringPass().run(
            module: module,
            ctx: KIRContext(diagnostics: ctx.diagnostics, options: ctx.options, interner: ctx.interner, sema: sema)
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try checkSourceCalls()
    }
}

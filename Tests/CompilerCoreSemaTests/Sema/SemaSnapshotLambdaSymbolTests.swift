@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SemaSnapshotLambdaSymbolTests {
    private func codec(owners: [Int32], nonLambdaOwners: [Int32] = []) -> SemaSnapshotCodec {
        let expressions = (owners + nonLambdaOwners).map { ExprID(rawValue: $0) }
        let lambdas = Set(expressions.prefix(owners.count))
        return SemaSnapshotCodec(
            interner: StringInterner(), symbols: SymbolTable(), types: TypeSystem(), localSymbols: [],
            exprMapping: SnapshotExprMapping(
                relativeIndex: { expressions.firstIndex(of: $0) },
                expr: { expressions.indices.contains($0) ? expressions[$0] : nil },
                isLambda: { lambdas.contains($0) }
            )
        )
    }

    @Test
    func preservesRawIDsAtOwnerAndSlotBoundaries() {
        let codec = codec(owners: [0, 1, 8_384_701])
        let vectors: [(index: Int, slot: Int, rawValue: Int32)] = [
            (0, 0, -1_000_000),
            (0, 255, -1_000_255),
            (1, 0, -1_000_256),
            (1, 255, -1_000_511),
            (2, 0, -2_147_483_456),
            (2, 192, .min),
        ]
        for vector in vectors {
            let ref = SnapshotSymbol.lambdaParameter(lambdaIndex: vector.index, slot: vector.slot)
            let symbol = SymbolID(rawValue: vector.rawValue)
            #expect(codec.encode(symbol: symbol) == ref)
            #expect(codec.decode(symbol: ref) == symbol)
        }
    }

    @Test
    func remapsTheSameRelativeOwnerToADifferentLiveID() {
        let source = codec(owners: [2, 5])
        let target = codec(owners: [18, 21])
        let original = SymbolID(rawValue: -1_001_283)
        let remapped = SymbolID(rawValue: -1_005_379)
        let ref = SnapshotSymbol.lambdaParameter(lambdaIndex: 1, slot: 3)
        #expect(source.encode(symbol: original) == ref)
        #expect(target.decode(symbol: ref) == remapped)
        #expect(target.encode(symbol: remapped) == ref)
    }

    @Test
    func rejectsSymbolsOutsideTheBandOrWithoutALambdaOwner() {
        let codec = codec(owners: [0], nonLambdaOwners: [1])
        let invalid: [Int32] = [-1_001_024, -1_000_256, -999_999, -1, 0, 1, .max]
        for rawValue in invalid {
            #expect(codec.encode(symbol: SymbolID(rawValue: rawValue)) == nil)
        }
    }

    @Test
    func rejectsUnrepresentableSnapshotReferences() {
        let codec = codec(owners: [0, 1, 8_384_701, 8_384_702, -1, .max], nonLambdaOwners: [2])
        let invalid: [(index: Int, slot: Int)] = [
            (0, -1), (0, 256), (0, .min), (0, .max), (2, 193), (3, 0), (4, 0), (5, 0),
            (6, 0), (7, 0),
        ]
        for (index, slot) in invalid {
            #expect(codec.decode(symbol: .lambdaParameter(lambdaIndex: index, slot: slot)) == nil)
        }
    }

    @Test
    func liveEncodingPreservesIDsOutsideTheSnapshotDomain() {
        let zero = ExprID(rawValue: 0)
        let last = ExprID(rawValue: 8_384_701)
        #expect(LeanParser.liveLambdaParameterSymbol(owner: zero, slot: 256).rawValue == -1_000_256)
        #expect(LeanParser.liveLambdaParameterSymbol(owner: last, slot: 193).rawValue == .min)
    }

    @Test
    func malformedRelativeOwnerRejectsRestoration() throws {
        let ctx = try semaContext(from: """
            fun earlier(): Int = 1 + 2
            fun compute(n: Int): Int {
                val f = { y: Int -> y + n }
                return f(2)
            }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declaration = try #require(sema.bindings.declSymbols.keys.first {
            if case let .funDecl(function) = ast.arena.decl($0) {
                return ctx.interner.resolve(function.name) == "compute"
            }
            return false
        })
        var snapshot = try #require(FunctionBodySemaSnapshot.capture(
            declID: declaration, ast: ast, sema: sema, interner: ctx.interner
        ))
        let original = try #require(snapshot.identifierSymbols.first {
            if case .lambdaParameter = $0.value { return true }
            return false
        })
        for invalidIndex in [Int.min, -1, Int(Int32.max), Int.max] {
            snapshot.identifierSymbols = [
                .init(index: original.index, value: .lambdaParameter(lambdaIndex: invalidIndex, slot: 0)),
            ]
            #expect(snapshot.restore(declID: declaration, ast: ast, sema: sema, interner: ctx.interner) == nil)
        }
    }
}

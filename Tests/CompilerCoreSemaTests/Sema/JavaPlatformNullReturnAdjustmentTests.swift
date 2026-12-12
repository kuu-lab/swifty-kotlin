@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JavaPlatformNullReturnAdjustmentTests {
    @Test(arguments: [Nullability.nonNull, .nullable, .platformType])
    func adjustsSupportedReturnKinds(nullability: Nullability) {
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let classParameter = SymbolID(rawValue: 1)
        let memberParameter = SymbolID(rawValue: 2)
        let cases: [(TypeKind, Nullability)] = [
            (.typeParam(TypeParamType(symbol: classParameter, nullability: nullability)), .platformType),
            (.typeParam(TypeParamType(symbol: memberParameter, nullability: nullability)), nullability),
            (.classType(ClassType(classSymbol: SymbolID(rawValue: 3), nullability: nullability)), .platformType),
            (.stringStruct(nullability), .platformType),
            (.any(nullability), .platformType),
            (.primitive(.int, nullability), nullability),
        ]

        for (kind, nullableOutcome) in cases {
            let original = types.make(kind)
            let expected = types.withNullability(nullability == .nullable ? nullableOutcome : nullability, for: original)
            let actual = phase.javaPlatformNullReturnType(
                original,
                ownerFQName: ["java", "util", "LinkedList"],
                memberName: "peekLast",
                classTypeParameterSymbols: [classParameter],
                types: types
            )
            #expect(actual == expected, "\(kind)")
        }
    }

    @Test
    func adjustsOnlyImmediateTypeParameterArgumentsOfNullableClasses() {
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let parameter = SymbolID(rawValue: 1)
        let classSymbol = SymbolID(rawValue: 2)
        let capture = CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: types.nullableAnyType)
        let plain = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let nullableCapture = types.make(.typeParam(TypeParamType(
            symbol: parameter, nullability: .nullable, capture: capture
        )))
        let platformCapture = types.make(.typeParam(TypeParamType(
            symbol: parameter, nullability: .platformType, capture: capture
        )))
        let platform = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .platformType)))
        let nested = types.make(.classType(ClassType(classSymbol: SymbolID(rawValue: 3), args: [.invariant(plain)])))
        let inputArguments: [TypeArg] = [
            .invariant(plain), .in(nullableCapture), .out(plain), .star,
            .invariant(platform), .invariant(nested), .out(types.nullableAnyType),
        ]
        let expectedArguments: [TypeArg] = [
            .invariant(platform), .in(platformCapture), .out(platform), .star,
            .invariant(platform), .invariant(nested), .out(types.nullableAnyType),
        ]
        let enclosingArguments: [TypeArg] = [.invariant(plain)]

        for nullability in [Nullability.nullable, .nonNull, .platformType] {
            let original = types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: inputArguments,
                enclosingTypeArgs: enclosingArguments,
                nullability: nullability
            )))
            let expected = nullability == .nullable ? types.make(.classType(ClassType(
                classSymbol: classSymbol,
                args: expectedArguments,
                enclosingTypeArgs: enclosingArguments,
                nullability: .platformType
            ))) : original
            let actual = phase.javaPlatformNullReturnType(
                original,
                ownerFQName: ["java", "util", "NavigableMap"],
                memberName: "firstEntry",
                classTypeParameterSymbols: [],
                types: types
            )
            #expect(actual == expected, "\(nullability)")
        }
    }

    @Test
    func bundledPriorityQueueComparatorKeepsAnInProjectedPlatformArgument() throws {
        let path = "__bundled_priority_queue.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package java.util
        interface ReturnComparator<T>
        class PriorityQueue<E> {
            fun comparator(): ReturnComparator<in E>? = null
        }
        """.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let symbol = try #require(sema.symbols.lookup(
            fqName: ["java", "util", "PriorityQueue", "comparator"].map(ctx.interner.intern)
        ))
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        let parameter = try #require(signature.typeParameterSymbols.first)
        let platformArgument = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .platformType)))
        guard case let .classType(returnType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected Comparator class return type")
            return
        }
        #expect(returnType.nullability == .platformType)
        #expect(returnType.args == [.in(platformArgument)])
    }
}

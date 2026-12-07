import Testing
@testable import CompilerCore

@Suite("Method type parameter bounds")
struct MethodTypeParameterBoundsTests {
    @Test func mergesSignatureAndSymbolTableBoundsInBinderOrder() {
        let types = TypeSystem()
        let table = SymbolTable()
        types.symbolTable = table
        let binders = (0..<4).map { SymbolID(rawValue: Int32($0)) }
        let first = TypeID(rawValue: 100)
        let second = TypeID(rawValue: 101)
        let third = TypeID(rawValue: 102)
        table.setTypeParameterUpperBounds([first], for: binders[0])
        table.setTypeParameterUpperBounds([third, second, .invalid], for: binders[1])
        table.setTypeParameterUpperBounds([second, first], for: binders[2])
        let signature = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: binders,
            typeParameterUpperBoundsList: [[third], [second, first, second]],
            classTypeParameterCount: 1
        )
        let bounds = methodTypeParameterBounds(signature, types: types)
        #expect(bounds == [[second, first, second, third, .invalid], [second, first], [types.nullableAnyType]])
    }

    @Test func handlesMissingSymbolTableAndClassOnlySignatures() {
        let types = TypeSystem()
        let method = SymbolID(rawValue: 0)
        let bound = TypeID(rawValue: 100)
        let withoutTable = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method, SymbolID(rawValue: 1)],
            typeParameterUpperBounds: [bound]
        )
        #expect(methodTypeParameterBounds(withoutTable, types: types) == [[bound], [types.nullableAnyType]])
        let onlyClass = FunctionSignature(
            parameterTypes: [],
            returnType: types.nullableAnyType,
            typeParameterSymbols: [method],
            typeParameterUpperBoundsList: [[bound]],
            classTypeParameterCount: 1
        )
        #expect(methodTypeParameterBounds(onlyClass, types: types).isEmpty)
    }

    @Test func preservesRepeatedStoredBoundsAbsentFromDeclarations() throws {
        let result = try #require(LeanParser.runScan(MethodTypeParameterBoundsInput(
            words: [2, 4, 9, 9, 4, 9, 4, 7],
            binderCount: 1,
            classBinderCount: 0,
            defaultBound: 0
        )))
        #expect(result.valid)
        #expect(result.bounds == [5, 9, 9, 4, 4, 7])
    }

    @Test func rejectsTruncatedAndTrailingBinderWords() throws {
        for words: [UInt64] in [[0, 2, 5], [0, 0, 5], [UInt64.max, 0]] {
            let result = try #require(LeanParser.runScan(MethodTypeParameterBoundsInput(
                words: words,
                binderCount: 1,
                classBinderCount: 0,
                defaultBound: 0
            )))
            #expect(!result.valid)
            #expect(result.bounds.isEmpty)
        }
    }
}

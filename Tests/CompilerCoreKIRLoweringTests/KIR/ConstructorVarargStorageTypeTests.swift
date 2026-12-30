@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorVarargStorageTypeTests {
    @Test
    func actualConstructorVarargsUsePrimitiveAndProjectedReferenceStorage() throws {
        let context = try kirContext(from: """
        class Ints(vararg val values: Int)
        class Strings(vararg val values: String)
        class Nullable(vararg val values: Int?)
        class Generic<T>(vararg val values: T)
        class Plain(val value: Int)
        class Secondary(val number: Int) {
            constructor(vararg values: String) : this(values.size)
        }
        enum class Choice(vararg val values: Int) { A(1, 2), B() }
        fun ints(): Ints = Ints(1, 2)
        fun strings(): Strings = Strings("a", "b")
        fun nullable(): Nullable = Nullable(1, null)
        fun generic(): Generic<String> = Generic<String>("x", "y")
        fun plain(): Plain = Plain(7)
        fun secondary(): Secondary = Secondary("a", "b")
        fun enumValue(): Choice = Choice.A
        fun refs(): (IntArray) -> Ints = ::Ints
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let types = sema.types
        let interner = context.interner
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let intArray = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "IntArray"].map(interner.intern)))
        let array = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Array"].map(interner.intern)))
        let primitive = types.make(.classType(ClassType(classSymbol: intArray, args: [])))
        let nullableInt = types.makeNullable(types.intType)
        func expectedReference(_ element: TypeID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: array, args: [.out(element)])))
        }
        func storage(_ element: TypeID, flags: [Bool]) -> TypeID {
            driver.constructorParameterStorageType(
                at: 0, signature: FunctionSignature(
                    parameterTypes: [element], returnType: types.unitType, valueParameterIsVararg: flags
                ), sema: sema, interner: interner
            )
        }
        #expect(storage(types.intType, flags: [true]) == primitive)
        #expect(storage(types.stringType, flags: [true]) == expectedReference(types.stringType))
        #expect(storage(nullableInt, flags: [true]) == expectedReference(nullableInt))
        #expect(storage(types.intType, flags: [false]) == types.intType)
        #expect(storage(types.intType, flags: []) == types.intType)
        let generic = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: -1234), nullability: .nonNull)))
        #expect(storage(generic, flags: [true]) == expectedReference(generic))
        // No array declarations available: preserve the original element type.
        let (emptySema, _, emptyTypes, emptyInterner) = makeSemaModule()
        for element in [emptyTypes.intType, emptyTypes.stringType, emptyTypes.makeNullable(emptyTypes.intType)] {
            #expect(driver.constructorParameterStorageType(
                at: 0, signature: FunctionSignature(
                    parameterTypes: [element], returnType: emptyTypes.unitType, valueParameterIsVararg: [true]
                ), sema: emptySema, interner: emptyInterner
            ) == element)
        }
    }
}

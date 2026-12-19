#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct ReifiedTypeTokenCaptureTests {
    @Test
    func collectsFirstReifiedSymbolsAcrossOrderedTypeShapes() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let first = defineSemanticSymbol(
            in: fixture,
            kind: .typeParameter,
            fqName: ["pkg", "first"],
            flags: [.reifiedTypeParameter]
        )
        let second = defineSemanticSymbol(
            in: fixture,
            kind: .typeParameter,
            fqName: ["pkg", "second"],
            flags: [.reifiedTypeParameter]
        )
        let third = defineSemanticSymbol(
            in: fixture,
            kind: .typeParameter,
            fqName: ["pkg", "third"],
            flags: [.reifiedTypeParameter]
        )
        let erased = defineSemanticSymbol(in: fixture, kind: .typeParameter, fqName: ["pkg", "erased"])
        let box = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["pkg", "Box"])

        let firstType = fixture.types.make(.typeParam(TypeParamType(symbol: first, nullability: .nullable)))
        let secondType = fixture.types.make(.typeParam(TypeParamType(symbol: second)))
        let thirdType = fixture.types.make(.typeParam(TypeParamType(symbol: third)))
        let erasedType = fixture.types.make(.typeParam(TypeParamType(symbol: erased)))
        let intersection = fixture.types.make(.intersection([secondType, firstType]))
        let projected = fixture.types.make(.classType(ClassType(
            classSymbol: box,
            args: [.out(firstType), .star, .in(thirdType), .invariant(firstType), .in(erasedType)]
        )))
        let kClass = fixture.types.make(.kClassType(KClassType(argument: secondType)))
        let function = fixture.types.make(.functionType(FunctionType(
            contextReceivers: [firstType],
            receiver: intersection,
            params: [projected],
            returnType: kClass
        )))

        let symbols = LeanReifiedTypeTokenCapture.symbols(in: [function, firstType], sema: fixture.sema)

        #expect(symbols == [first, second, third])
    }

}
#endif

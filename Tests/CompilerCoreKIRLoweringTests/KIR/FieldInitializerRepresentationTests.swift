@testable import CompilerCore
import Testing

@Suite
struct KIRDefaultFieldInitializerLeanTests {
    @Test
    func floatingPointLiteralsUseTheDestinationAndLiteralPrecision() {
        let types = TypeSystem()
        let halfway = Double(Float.leastNonzeroMagnitude) / 2
        let magnitudes: [Double] = [
            0, .leastNonzeroMagnitude, halfway.nextDown, halfway, halfway.nextUp,
            Double(Float.leastNonzeroMagnitude), Double(Float.leastNormalMagnitude),
            1, Double(Float.greatestFiniteMagnitude), .greatestFiniteMagnitude, .infinity, .nan,
        ]

        for value in magnitudes + magnitudes.map({ -$0 }) {
            let roundedFloat = Float(value)
            let cases: [(TypeID, KIRExprKind, Bool)] = [
                (types.floatType, .floatLiteral(value), roundedFloat.bitPattern == 0),
                (types.floatType, .doubleLiteral(value), roundedFloat.bitPattern == 0),
                (types.doubleType, .floatLiteral(value), Double(roundedFloat).bitPattern == 0),
                (types.doubleType, .doubleLiteral(value), value.bitPattern == 0),
            ]
            for (field, literal, expected) in cases {
                #expect(KIRDefaultFieldInitializer.isDefaultValue(literal, for: field, types: types) == expected)
            }
        }
    }

    @Test
    func onlyMatchingZeroLiteralKindsAreOmitted() {
        let types = TypeSystem()
        let zeroes: [KIRExprKind] = [
            .boolLiteral(false), .charLiteral(0), .intLiteral(0), .longLiteral(0),
            .uintLiteral(0), .ulongLiteral(0), .floatLiteral(0), .doubleLiteral(0),
        ]
        let nonDefaults: [KIRExprKind] = [
            .boolLiteral(true), .charLiteral(1), .intLiteral(.min), .longLiteral(-1),
            .uintLiteral(1), .ulongLiteral(.max), .floatLiteral(1), .doubleLiteral(1),
            .null, .unit, .temporary(0),
        ]
        let primitives: [(PrimitiveType, [KIRExprKind])] = [
            (.boolean, [.boolLiteral(false)]),
            (.char, [.charLiteral(0)]),
            (.byte, [.intLiteral(0), .longLiteral(0)]),
            (.short, [.intLiteral(0), .longLiteral(0)]),
            (.int, [.intLiteral(0), .longLiteral(0)]),
            (.long, [.intLiteral(0), .longLiteral(0)]),
            (.ubyte, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.ushort, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.uint, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.ulong, [.intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0)]),
            (.float, [.floatLiteral(0), .doubleLiteral(0)]),
            (.double, [.floatLiteral(0), .doubleLiteral(0)]),
        ]

        for (primitive, defaults) in primitives {
            let field = types.make(.primitive(primitive, .nonNull))
            for literal in zeroes + nonDefaults {
                #expect(KIRDefaultFieldInitializer.isDefaultValue(literal, for: field, types: types) == defaults.contains(literal))
            }
        }
    }

    @Test
    func nullDefaultsDistinguishNullableAndPlatformFields() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        for nullability: Nullability in [.nonNull, .nullable, .platformType] {
            let shapes: [TypeKind] = [
                .any(nullability), .stringStruct(nullability),
                .primitive(.int, nullability),
                .classType(ClassType(classSymbol: symbol, args: [], nullability: nullability)),
                .typeParam(TypeParamType(symbol: symbol, nullability: nullability)),
                .functionType(FunctionType(params: [], returnType: types.unitType, nullability: nullability)),
                .kClassType(KClassType(argument: types.anyType, nullability: nullability)),
            ]
            for shape in shapes {
                let field = types.make(shape)
                let acceptsZero = shape == .primitive(.int, .nonNull)
                #expect(KIRDefaultFieldInitializer.isDefaultValue(.null, for: field, types: types) == (nullability == .nullable))
                #expect(KIRDefaultFieldInitializer.isDefaultValue(.intLiteral(0), for: field, types: types) == acceptsZero)
            }
        }

        let otherShapes: [(TypeKind, Bool)] = [
            (.unit, false), (.nullableUnit, true), (.platformUnit, true), (.error, false),
            (.nothing(.nonNull), false), (.nothing(.nullable), true), (.nothing(.platformType), true),
            (.intersection([types.make(.any(.nullable)), types.make(.stringStruct(.nullable))]), false),
        ]
        for (shape, expected) in otherShapes {
            let field = types.make(shape)
            #expect(KIRDefaultFieldInitializer.isDefaultValue(.null, for: field, types: types) == expected)
            #expect(!KIRDefaultFieldInitializer.isDefaultValue(.unit, for: field, types: types))
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KlibFloatingFieldInitializerTests {
    @Test
    func importedConstructorOmitsPositiveZeroAndStoresNegativeZero() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/floating-field-initializers.klib")

        try withTemporaryFile(contents: """
        import klibfieldinitializers.FloatingFieldInitializers
        fun main() { FloatingFieldInitializers() }
        """) { path in
            let context = makeCompilationContext(
                inputs: [path],
                searchPaths: [fixture.path],
                includeStdlib: false
            )
            try runToKIR(context)
            let sema = try #require(context.sema)
            let module = try #require(context.kir)
            let constructor = try #require(findAllKIRFunctions(in: module).first {
                context.interner.resolve($0.name) == "<init>"
            })
            let stores = constructor.body.compactMap { instruction -> (offset: KIRExprID, value: KIRExprID)? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      context.interner.resolve(callee) == "kk_array_set"
                else { return nil }
                #expect(arguments.count == 3)
                guard arguments.count == 3 else { return nil }
                return (arguments[1], arguments[2])
            }
            let storedValues = stores.map { $0.value }
            #expect(storedValues.count == 2)
            let constants = Dictionary(uniqueKeysWithValues: constructor.body.compactMap {
                instruction -> (KIRExprID, KIRExprKind)? in
                guard case let .constValue(result, value) = instruction else { return nil }
                return (result, value)
            })
            // The imported field offset must retain its literal arena kind,
            // integer type, and matching const instruction.
            for store in stores {
                let value = try #require(constants[store.offset])
                guard case .intLiteral = value else {
                    Issue.record("expected an integer field offset")
                    continue
                }
                #expect(module.arena.expr(store.offset) == value)
                #expect(module.arena.exprType(store.offset) == sema.types.intType)
            }
            let negatedTypes = constructor.body.compactMap { instruction -> TypeID? in
                guard case let .binary(.multiply, lhs, rhs, result) = instruction,
                      storedValues.contains(result)
                else { return nil }
                switch (constants[lhs], constants[rhs]) {
                case let (.floatLiteral(value), .floatLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.floatType
                case let (.doubleLiteral(value), .doubleLiteral(-1)) where value.bitPattern == 0:
                    return sema.types.doubleType
                default:
                    return nil
                }
            }
            #expect(Set(negatedTypes) == [sema.types.floatType, sema.types.doubleType])

            try LoweringPhase().run(context)
            #expect(context.errorDiagnostics.isEmpty)
        }
    }
}

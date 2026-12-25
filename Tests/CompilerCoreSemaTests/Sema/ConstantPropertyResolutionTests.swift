@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct ConstMemberFoldLeanTests {
    @Test
    func rejectsSourceOperatorsEvenWhenOperandTypesPermitArithmetic() throws {
        let context = try semaContext(from: """
            package customConstOperators
            operator fun Char.times(other: Int): Int = 999
            const val explicitCall = 'A'.times(2)
            const val builtinCall = 3.times(2)
            """, expecting: [
                .error("KSWIFTK-SEMA-0083", containing: "must be a compile-time constant expression"),
            ], includeStdlib: false)

        let sema = try #require(context.sema)
        let interner = context.interner
        let builtin = try #require(sema.symbols.lookup(
            fqName: ["customConstOperators", "builtinCall"].map(interner.intern)
        ))
        #expect(sema.symbols.constValueExprKind(for: builtin) == .intLiteral(6))
    }
}

extension ConstPropertyEvaluationTests {
    @Test
    func floatingPointConstantsAndAnnotationArgumentsUseTotalOrder() throws {
        let ctx = try semaContext(from: """
        package floatingcomparison

        const val zeroEquality = -0.0f == 0.0f
        const val nanOrder = (0.0 / 0.0) > (1.0 / 0.0)

        annotation class FloatingComparison(val zero: Boolean, val nan: Boolean)
        @FloatingComparison(0.0f > -0.0f, (0.0 / 0.0) == (0.0 / 0.0))
        class Tagged {}
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let packageName = ctx.interner.intern("floatingcomparison")
        for (name, expected) in [
            ("zeroEquality", KIRExprKind.boolLiteral(false)),
            ("nanOrder", .boolLiteral(true)),
        ] {
            let symbol = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern(name)]))
            #expect(sema.symbols.constValueExprKind(for: symbol) == expected, "Incorrect constant for \(name)")
        }

        let tagged = try #require(sema.symbols.lookup(fqName: [packageName, ctx.interner.intern("Tagged")]))
        let annotation = try #require(sema.symbols.annotations(for: tagged).first { $0.annotationFQName == "floatingcomparison.FloatingComparison" })
        let factory = try #require(annotation.factorySymbol)
        let construction = try #require(sema.bindings.annotationFactoryExpressions[factory])
        guard case let .call(_, _, arguments, _) = ast.arena.expr(construction) else {
            Issue.record("Expected an annotation constructor call")
            return
        }

        let evaluator = ConstPropertyEvaluator(ast: ast, sema: sema, interner: ctx.interner)
        #expect(arguments.map { evaluator.constantExpression($0.expr) } == [.boolLiteral(true), .boolLiteral(true)])
    }
}

#if canImport(Testing)
@Suite
struct ConstPropertyValidationTests {
    @Test
    func diagnosesMutableNullableClassConstant() throws {
        _ = try semaContext(from: "class Box { const var invalid: Int? = 1 }", expecting: [
            .error("KSWIFTK-SEMA-0403", containing: "only allowed on top level"),
            .error("KSWIFTK-SEMA-0400", containing: "modifier 'const' is not applicable to 'vars'"),
            .error("KSWIFTK-SEMA-0080", containing: "'const' modifier is not applicable to 'var'"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
            .error("KSWIFTK-SEMA-0083", containing: "initializer must be a compile-time constant expression"),
        ], includeStdlib: false)
    }

    @Test
    func diagnosesGetterAtAccessorAndNullableTypeAtProperty() throws {
        let source = #"const val invalid: String? get() = "value""#
        let ctx = try semaContext(from: source, expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "cannot have a getter"),
            .error("KSWIFTK-SEMA-0082", containing: "type must be a primitive type or String"),
        ], includeStdlib: false)
        let getter = try #require(source.range(of: "get()"))
        let getterOffset = source[..<getter.lowerBound].utf8.count
        let getterDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0081", severity: .error).first)
        let typeDiagnostic = try #require(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0082", severity: .error).first)
        #expect(getterDiagnostic.primaryRange?.start.offset == getterOffset)
        #expect(typeDiagnostic.primaryRange?.start.offset == 0)
    }

    @Test
    func diagnosesMissingInitializerWithoutGetter() throws {
        _ = try semaContext(from: "const val missing: Int", expecting: [
            .error("KSWIFTK-SEMA-0081", containing: "'const val' must have an initializer"),
            .error("KSWIFTK-SEMA-0424", containing: "property must be initialized"),
        ], includeStdlib: false)
    }

    @Test
    func acceptsInferredAndAnnotatedConstantsInAllowedPositions() throws {
        _ = try semaContext(from: """
            const val TOP = 1
            object Named { const val VALUE: String = "value" }
            class Box { companion object { const val VALUE: Int = 2 } }
            var ordinary: Int? = 3
            """, includeStdlib: false)
    }
}
#endif

#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension LoweringPassRegressionTests {
    @Test
    func testInheritedGenericPropertyReferenceLeanSubstitution() throws {
        let variables = (0 ... 4).map { TypeVarID(rawValue: Int32($0)) }
        let first = TypeID(rawValue: 40)
        let second = TypeID(rawValue: Int32.min)
        let third = TypeID.invalid
        let assignments = try #require(LeanParser.liftedTypeArgumentSubstitution(
            variables: [variables[2], variables[0], nil, variables[4], variables[1]],
            arguments: [.invariant(first), .star, .invariant(first), .out(second), .in(third), .invariant(first)]
        ))
        #expect(assignments == [variables[2]: first, variables[4]: second, variables[1]: third])

        let shortAssignments = try #require(LeanParser.liftedTypeArgumentSubstitution(
            variables: variables.map(Optional.some),
            arguments: [.invariant(first)]
        ))
        #expect(shortAssignments == [variables[0]: first])
        #expect(LeanParser.liftedTypeArgumentSubstitution(variables: [variables[0]], arguments: [.star]) == [:])
        #expect(LeanParser.liftedTypeArgumentSubstitution(variables: [], arguments: [.invariant(first)]) == [:])
    }

    @Test
    func testInheritedGenericPropertyReferenceTagsSubstitutedReturnType() throws {
        let source = """
        interface H<T> { val parent: T? }
        interface A : H<A>

        fun main() {
            A::parent.returnType.toString()
            H<A>::parent.returnType.toString()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "InheritedGenericPropRef",
                emit: .kirDump,
                includeStdlib: false
            )
            try runToLowering(ctx)
            #expect(
                !ctx.diagnostics.hasError,
                "inherited generic property reference should lower: \(ctx.diagnostics.diagnostics.map(\.message))"
            )

            let module = try #require(ctx.kir)
            let taggedReturnTypes = findAllKIRFunctions(in: module).flatMap { function in
                function.body.flatMap { instruction -> [String] in
                    guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "kk_callable_ref_tag_kproperty",
                          arguments.count >= 3
                    else { return [] }
                    return function.body.compactMap { def in
                        guard case let .constValue(result, value) = def,
                              result == arguments[2],
                              case let .stringLiteral(name) = value
                        else { return nil }
                        return ctx.interner.resolve(name)
                    }
                }
            }
            #expect(taggedReturnTypes.contains("A?"), "A::parent must tag the substituted return type")
            #expect(taggedReturnTypes.contains("T?"), "H<A>::parent must keep the declared return type")
        }
    }
}
#endif

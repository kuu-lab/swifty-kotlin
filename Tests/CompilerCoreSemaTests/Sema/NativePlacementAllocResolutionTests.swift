@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NativePlacementAllocResolutionTests {
    @Test
    func allocUsesDeclaredPlacementMemberAndReifiedTypeArgument() throws {
        let context = try semaContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun allocate(scope: NativePlacement): IntVar = scope.alloc<IntVar>()
        fun allocateInherited(scope: MemScope): IntVar = scope.alloc<IntVar>()
        fun allocateNullable(scope: NativePlacement?): IntVar? = scope?.alloc<IntVar>()
        """)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let interner = context.interner
        let qualifiedPackage = ["kotlinx", "cinterop"].map { interner.intern($0) }
        let placement = try #require(sema.symbols.lookupNominal(
            fqName: qualifiedPackage + [interner.intern("NativePlacement")]
        ))
        let intVar = try #require(sema.symbols.lookupNominal(
            fqName: qualifiedPackage + [interner.intern("IntVar")]
        ))
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return name == interner.intern("alloc")
            default:
                return false
            }
        }
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == placement)
            #expect(binding.parameterMapping.isEmpty)
            #expect(binding.substitutedTypeArguments.count == 1)
            let argument = try #require(binding.substitutedTypeArguments.first)
            if case let .classType(type) = sema.types.kind(of: argument) {
                #expect(type.classSymbol == intVar)
            } else {
                Issue.record("Expected the explicit reified IntVar type argument")
            }
        }
    }

    @Test
    func allocRejectsTypeOutsideTheDeclaredUpperBound() throws {
        _ = try semaContext(from: """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.*

        fun bad(scope: NativePlacement) = scope.alloc<String>()
        """, expecting: [.error(atLeast: true)])
    }

    @Test
    func invalidMemberCannotFallBackToPrivatePackageExtension() throws {
        _ = try semaContext(from: ["""
        package kotlinx.cinterop
        private fun <T> NativePlacement.alloc(): T? = null
        """, """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        package consumer
        import kotlinx.cinterop.NativePlacement

        fun invalid(scope: NativePlacement) = scope.alloc<String>()
        """], expecting: [.error(atLeast: true)])
    }

}

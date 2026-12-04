@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AssignmentOverloadEligibilityLeanMigrationTests {
    @Test
    func eligibilityShortCircuitsBeforeLoadingSupertypes() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let root = SymbolID(rawValue: 42)
        let property = SymbolID(rawValue: 73)
        let target = types.make(.classType(ClassType(classSymbol: root, args: [], nullability: .nonNull)))
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { loaded.append($0) }

        func eligible(_ symbol: SymbolID?) -> Bool {
            TypeCheckHelpers().isAssignmentOverloadEligible(
                targetType: target, targetSymbol: symbol, sema: sema, interner: interner
            )
        }

        #expect(!eligible(property))
        sema.assignmentOverloadProperties.insert(property)
        #expect(!eligible(nil))
        #expect(!eligible(SymbolID(rawValue: 74)))
        sema.assignmentOverloadTypes.insert(SymbolID(rawValue: 91))
        #expect(eligible(property))
        #expect(loaded.isEmpty)
    }

    @Test
    func cyclicSupertypesTerminateWithAndWithoutReachableMark() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let root = SymbolID(rawValue: 42)
        let intermediate = SymbolID(rawValue: 73)
        let ancestor = SymbolID(rawValue: 91)
        symbols.setDirectSupertypes([intermediate], for: root)
        symbols.setDirectSupertypes([root, ancestor], for: intermediate)

        let target = types.make(.classType(ClassType(classSymbol: root, args: [], nullability: .nonNull)))
        func eligible() -> Bool {
            TypeCheckHelpers().isAssignmentOverloadEligible(
                targetType: target, targetSymbol: nil, sema: sema, interner: interner
            )
        }

        sema.assignmentOverloadTypes.insert(SymbolID(rawValue: 105))
        #expect(!eligible())
        sema.assignmentOverloadTypes.insert(ancestor)
        #expect(eligible())
    }

    @Test
    func pluginRewritesMarkedPropertyAndAssignmentThroughDiamond() throws {
        let context = try semaContext(
            from: """
            package example

            annotation class SupportsAssignment

            @SupportsAssignment
            interface Receiver {
                fun assign(value: Int)
            }
            interface Left : Receiver
            interface Right : Receiver
            interface Diamond : Left, Right

            class Unmarked {
                fun assign(value: Int) {}
            }
            class Holder {
                @SupportsAssignment val property = Unmarked()
            }

            fun update(diamond: Diamond, holder: Holder) {
                diamond = 1
                holder.property = 2
            }
            """,
            frontendFlags: ["plugin:org.jetbrains.kotlin.assignment:annotation=example.SupportsAssignment"],
            includeStdlib: false
        )
        let sema = try #require(context.sema)
        #expect(sema.pluginOverloadedAssignments.count == 2)
    }
}

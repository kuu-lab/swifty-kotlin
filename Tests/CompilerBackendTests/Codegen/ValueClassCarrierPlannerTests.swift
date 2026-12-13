import Foundation
@testable import CompilerCore
import Testing

@Suite("Value class carrier planner")
struct ValueClassCarrierPlannerTests {
    @Test("non-nullable value class always erases to the underlying carrier")
    func nonNullableErases() {
        for reference in [false, true] {
            for undNullable in [false, true] {
                let choice = LeanValueClassCarrierPlanner.authoritativeChoice(nullable: false, underlyingIsReference: reference, underlyingIsNullable: undNullable)
                #expect("\(choice)" == "eraseUnderlying")
            }
        }
    }

    @Test("nullable value class with non-null reference underlying uses the nullable reference")
    func nullableReferenceCarrier() {
        let choice = LeanValueClassCarrierPlanner.authoritativeChoice(nullable: true, underlyingIsReference: true, underlyingIsNullable: false)
        #expect("\(choice)" == "nullableReferenceUnderlying")
    }

    @Test("nullable primitive-backed value class stays boxed so null is distinguishable")
    func nullablePrimitiveStaysBoxed() {
        let choice = LeanValueClassCarrierPlanner.authoritativeChoice(nullable: true, underlyingIsReference: false, underlyingIsNullable: false)
        #expect("\(choice)" == "keepBoxed")
    }
}

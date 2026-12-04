import Foundation
@testable import CompilerCore
import Testing

@Suite("Value class carrier planner")
struct ValueClassCarrierPlannerTests {
    @Test("lean and legacy carrier choices agree everywhere")
    func exhaustiveChoiceParity() {
        var checked = 0
        for nullable in [false, true] {
            for underlyingIsReference in [false, true] {
                for underlyingIsNullable in [false, true] {
                    let lean = LeanValueClassCarrierPlanner.choice(
                        nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable
                    )
                    let legacy = LeanValueClassCarrierPlanner.fallbackChoice(
                        nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable
                    )
                    if let lean, "\(lean)" == "\(legacy)" {
                        checked += 1
                    } else {
                        Issue.record("mismatch at nullable=\(nullable) ref=\(underlyingIsReference) undNull=\(underlyingIsNullable)")
                    }
                }
            }
        }
        #expect(checked == 8)
    }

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

private extension LeanValueClassCarrierPlanner {
    static func fallbackChoice(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Choice {
        if !nullable { return .eraseUnderlying }
        if underlyingIsReference && !underlyingIsNullable { return .nullableReferenceUnderlying }
        return .keepBoxed
    }
}

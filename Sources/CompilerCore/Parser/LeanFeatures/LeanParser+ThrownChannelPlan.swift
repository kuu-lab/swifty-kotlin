import Foundation

extension LeanParser {
    private static let thrownSlotPlanEntry = featureSymbol("kswiftk_lean_parser_thrown_slot_plan", as: ThrownSlotPlan.self)

    private typealias ThrownSlotPlan = @convention(c) (UInt8, UInt8, UInt8) -> UInt8

    static func thrownSlotPlan(hasSlot: Bool, hasResult: Bool, hasCopyTarget: Bool) -> UInt8? {
        thrownSlotPlanEntry?(hasSlot ? 1 : 0, hasResult ? 1 : 0, hasCopyTarget ? 1 : 0)
    }
}

import Foundation

extension LeanParser {
    private typealias LocalSlotAllocate = @convention(c) (UInt64, UInt64) -> UInt64

    private static let localSlotAllocateEntry = featureSymbol(
        "kswiftk_lean_parser_local_slot_allocate", as: LocalSlotAllocate.self
    )

    static func allocateLocalSlotRaw(nextSlot: Int, width: Int) -> UInt64? {
        guard let allocate = localSlotAllocateEntry else { return nil }
        return allocate(UInt64(nextSlot), UInt64(width))
    }
}

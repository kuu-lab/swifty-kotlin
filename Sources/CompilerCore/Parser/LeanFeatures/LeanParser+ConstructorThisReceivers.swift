extension LeanParser {
    static func constructorThisReceiverOffsets(
        sources: [(type: TypeID?, companionType: TypeID?)],
        implicitStackCount: Int,
        errorType: TypeID
    ) -> [Int]? {
        func encode(_ type: TypeID?) -> UInt64 {
            type.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? .max
        }

        guard sources.count >= 2, (0 ... sources.count - 2).contains(implicitStackCount) else { return nil }
        let types = sources.flatMap { [encode($0.type), encode($0.companionType)] }
        guard let result = runScan(ConstructorThisReceiverTowerInput(
            types: types,
            errorType: encode(errorType),
            implicitStackCount: UInt64(implicitStackCount)
        )), result.offsets.allSatisfy({ $0 < UInt64(types.count) && types[Int($0)] != .max })
        else { return nil }
        return result.offsets.map(Int.init)
    }

    static func firstCompatibleConstructorThisReceiver(_ compatibility: [UInt8]) -> Int?? {
        guard let result = runScan(ConstructorThisReceiverSelectionInput(compatibility: compatibility)),
              result.offset <= UInt64(compatibility.count)
        else { return nil }
        return .some(result.offset == UInt64(compatibility.count) ? nil : Int(result.offset))
    }
}

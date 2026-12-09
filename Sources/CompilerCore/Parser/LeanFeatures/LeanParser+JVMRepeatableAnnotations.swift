import Foundation

extension LeanParser {
    enum JVMRepeatableAnnotationItem {
        case single(Int)
        case container([Int])
    }

    enum JVMRepeatableAnnotationPlan {
        case items([JVMRepeatableAnnotationItem])
        case missingContainer(descriptor: UInt64)
        case explicitContainerMixed(descriptor: UInt64)
    }

    /// Runs the Lean repeatable-annotation grouping plan over interned
    /// descriptor ids. `containerIds` is indexed by descriptor id - 1 and
    /// uses 0 for descriptors without a container.
    static func repeatableAnnotationPlan(
        descriptorIds: [UInt64], containerIds: [UInt64]
    ) -> JVMRepeatableAnnotationPlan? {
        var values: [UInt64] = [UInt64(descriptorIds.count)]
        values.append(contentsOf: descriptorIds)
        values.append(UInt64(containerIds.count))
        values.append(contentsOf: containerIds)
        guard let result = runScan(JVMRepeatableAnnotationsInput(values: values)),
              result.valid == 1
        else { return nil }
        switch result.error {
        case 1:
            return .missingContainer(descriptor: result.errorDescriptor)
        case 2:
            return .explicitContainerMixed(descriptor: result.errorDescriptor)
        case 0:
            break
        default:
            return nil
        }
        var items: [JVMRepeatableAnnotationItem] = []
        var cursor = 0
        let flat = result.items
        while cursor < flat.count {
            guard cursor + 1 < flat.count else { return nil }
            let kind = flat[cursor]
            if kind == 0 {
                guard flat[cursor + 1] <= UInt64(Int.max) else { return nil }
                items.append(.single(Int(flat[cursor + 1])))
                cursor += 2
            } else if kind == 1 {
                let memberCount = flat[cursor + 1]
                guard memberCount <= UInt64(Int.max) else { return nil }
                let count = Int(memberCount)
                guard cursor + 2 + count <= flat.count else { return nil }
                var members: [Int] = []
                members.reserveCapacity(count)
                for index in 0 ..< count {
                    let member = flat[cursor + 2 + index]
                    guard member <= UInt64(Int.max) else { return nil }
                    members.append(Int(member))
                }
                items.append(.container(members))
                cursor += 2 + count
            } else {
                return nil
            }
        }
        guard cursor == flat.count else { return nil }
        return .items(items)
    }
}

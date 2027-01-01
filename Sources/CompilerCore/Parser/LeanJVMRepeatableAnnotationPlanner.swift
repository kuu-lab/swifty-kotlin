import CompilerJVMABI

/// Groups repeatable JVM annotation instances in authoritative descriptor order.
package enum LeanJVMRepeatableAnnotationPlanner {
    package static func group(
        _ annotations: [CompilerJVMABI.JVMAnnotation],
        resolveContainer: (String) throws -> String?
    ) throws -> [CompilerJVMABI.JVMAnnotation] {
        // Intern descriptors so the Lean planner decides grouping, ordering,
        // and error classification over numeric ids. Ids are assigned in
        // first-appearance order; container descriptors share the same
        // injective id space so the explicit-container conflict check is a
        // plain equality test.
        var idsByDescriptor: [String: UInt64] = [:]
        var orderedDescriptors: [String] = []
        func intern(_ descriptor: String) -> UInt64 {
            if let id = idsByDescriptor[descriptor] { return id }
            let id = UInt64(idsByDescriptor.count + 1)
            idsByDescriptor[descriptor] = id
            orderedDescriptors.append(descriptor)
            return id
        }
        let descriptorIds = annotations.map { intern($0.descriptor) }
        let distinctCount = orderedDescriptors.count
        var counts = [Int](repeating: 0, count: distinctCount + 1)
        for id in descriptorIds { counts[Int(id)] += 1 }

        // Resolve containers in first-appearance order, matching the
        // pre-migration error ordering for invalid @JvmRepeatable shapes.
        // Resolution stops at the first missing container or explicit
        // container conflict: the pre-migration loop threw there before
        // touching later descriptors, and the Lean planner reports the same
        // first error because it scans in the same order.
        var containerNames = [String?](repeating: nil, count: distinctCount + 1)
        for (index, descriptor) in orderedDescriptors.enumerated() {
            let id = index + 1
            guard counts[id] >= 2 else { continue }
            let className = String(descriptor.dropFirst().dropLast())
            let resolved = try resolveContainer(className)
            guard let name = resolved else { break }
            containerNames[id] = name
            // Only annotation descriptors have been interned at this point.
            if idsByDescriptor["L" + name + ";"] != nil { break }
        }
        let containerIds = containerNames.dropFirst().map { name in
            name.map { intern("L" + $0 + ";") } ?? 0
        }

        guard let plan = LeanParser.repeatableAnnotationPlan(
            descriptorIds: descriptorIds, containerIds: containerIds
        ) else {
            throw JVMFrontendError(message: "Unable to run the bundled Lean repeatable annotation planner. Build it with Scripts/build_lean.sh.")
        }
        switch plan {
        case .missingContainer:
            throw JVMFrontendError(message: "Repeated JVM annotation is missing @Repeatable or @JvmRepeatable.")
        case .explicitContainerMixed:
            throw JVMFrontendError(message: "A repeated annotation and its explicit container cannot be used together.")
        case .items(let items):
            var output: [CompilerJVMABI.JVMAnnotation] = []
            output.reserveCapacity(items.count)
            for item in items {
                switch item {
                case .single(let index):
                    output.append(annotations[index])
                case .container(let members):
                    guard let first = members.first else { continue }
                    let descriptor = annotations[first].descriptor
                    guard let id = idsByDescriptor[descriptor].map(Int.init),
                          let name = containerNames[id] else {
                        throw JVMFrontendError(message: "Repeated JVM annotation is missing @Repeatable or @JvmRepeatable.")
                    }
                    output.append(CompilerJVMABI.JVMAnnotation(
                        descriptor: "L" + name + ";",
                        values: [("value", .array(members.map { .annotation(annotations[$0]) }))],
                        visible: annotations[first].visible
                    ))
                }
            }
            return output
        }
    }
}

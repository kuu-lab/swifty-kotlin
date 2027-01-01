/// Typed call-site facts for Glance activity action lowering.
package enum LeanJVMGlanceActivityCallPlanner {
    package enum Route: Equatable {
        case none
        case ordinary
        case `default`
    }

    package enum Slot: Equatable {
        case activity
        case explicitParameters
        case zeroParameters
        case defaultMask
        case zeroMarker
    }

    package struct CallPlan: Equatable {
        package let requiresDiagnostic: Bool
        package let route: Route
        package let arguments: [Slot]
        package let mask: UInt32
    }

    package static func plan(
        hasTypeArgument: Bool,
        isConcreteClass: Bool,
        hasParametersArgument: Bool
    ) -> CallPlan? {
        guard let result = LeanParser.runWordBatch([GlanceActivityActionCallInput(
            hasTypeArgument: hasTypeArgument,
            isConcreteClass: isConcreteClass,
            hasParametersArgument: hasParametersArgument
        )])?.first,
              result.argumentCount <= 4,
              result.mask <= UInt64(UInt32.max)
        else { return nil }

        let count = Int(result.argumentCount)
        let encoded = [result.firstArgument, result.secondArgument, result.thirdArgument, result.fourthArgument]
        guard encoded[count...].allSatisfy({ $0 == 255 }) else { return nil }
        var arguments: [Slot] = []
        arguments.reserveCapacity(count)
        for word in encoded.prefix(count) {
            switch word {
            case 0: arguments.append(.activity)
            case 1: arguments.append(.explicitParameters)
            case 2: arguments.append(.zeroParameters)
            case 3: arguments.append(.defaultMask)
            case 4: arguments.append(.zeroMarker)
            default: return nil
            }
        }

        let route: Route
        switch result.route {
        case 0: route = .none
        case 1: route = .ordinary
        case 2: route = .default
        default: return nil
        }
        guard result.requiresDiagnostic == (route == .none) else { return nil }
        return CallPlan(
            requiresDiagnostic: result.requiresDiagnostic,
            route: route,
            arguments: arguments,
            mask: UInt32(result.mask)
        )
    }
}

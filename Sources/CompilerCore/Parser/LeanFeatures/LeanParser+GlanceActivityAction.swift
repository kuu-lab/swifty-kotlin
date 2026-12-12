import Foundation

struct JVMGlanceActivityTargetScan: Equatable {
    let reifiedIndex: Int?
    let ordinaryIndex: Int?
    let defaultIndex: Int?

    var complete: (reified: Int, ordinary: Int, defaults: Int)? {
        guard let reifiedIndex, let ordinaryIndex, let defaultIndex else { return nil }
        return (reifiedIndex, ordinaryIndex, defaultIndex)
    }
}

enum JVMGlanceActivityCallRoute: Equatable {
    case none
    case ordinary
    case `default`
}

enum JVMGlanceActivityArgumentSlot: Equatable {
    case activity
    case explicitParameters
    case zeroParameters
    case defaultMask
    case zeroMarker
}

struct JVMGlanceActivityCallPlan: Equatable {
    let requiresDiagnostic: Bool
    let route: JVMGlanceActivityCallRoute
    let arguments: [JVMGlanceActivityArgumentSlot]
    let mask: UInt32
}

extension LeanParser {
    static func glanceActivityActionTargetScan(
        ordinaryMethods: [JVMForeignMethod],
        defaultArgumentMethods: [JVMForeignMethod]
    ) -> JVMGlanceActivityTargetScan? {
        var bytes: [UInt8] = []
        guard appendLength(ordinaryMethods.count, to: &bytes) else { return nil }
        for method in ordinaryMethods {
            guard appendFrame(method.owner, to: &bytes),
                  appendFrame(method.name, to: &bytes),
                  appendFrame(method.descriptor, to: &bytes)
            else { return nil }
            bytes.append(method.isStatic ? 1 : 0)
        }
        guard appendLength(defaultArgumentMethods.count, to: &bytes) else { return nil }
        for method in defaultArgumentMethods {
            guard appendFrame(method.name, to: &bytes),
                  appendFrame(method.descriptor, to: &bytes)
            else { return nil }
        }

        guard let result = runScan(GlanceActivityActionTargetInput(bytes: bytes)),
              result.words.count == 3,
              let reifiedIndex = decodeIndex(result.words[0], count: ordinaryMethods.count),
              let ordinaryIndex = decodeIndex(result.words[1], count: ordinaryMethods.count),
              let defaultIndex = decodeIndex(result.words[2], count: defaultArgumentMethods.count)
        else { return nil }
        return JVMGlanceActivityTargetScan(
            reifiedIndex: reifiedIndex,
            ordinaryIndex: ordinaryIndex,
            defaultIndex: defaultIndex
        )
    }

    static func glanceActivityActionCallPlan(
        hasTypeArgument: Bool,
        isConcreteClass: Bool,
        hasParametersArgument: Bool
    ) -> JVMGlanceActivityCallPlan? {
        guard let result = runWordBatch([GlanceActivityActionCallInput(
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
        var arguments: [JVMGlanceActivityArgumentSlot] = []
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

        let route: JVMGlanceActivityCallRoute
        switch result.route {
        case 0: route = .none
        case 1: route = .ordinary
        case 2: route = .default
        default: return nil
        }
        guard result.requiresDiagnostic == (route == .none) else { return nil }
        return JVMGlanceActivityCallPlan(
            requiresDiagnostic: result.requiresDiagnostic,
            route: route,
            arguments: arguments,
            mask: UInt32(result.mask)
        )
    }

    private static func decodeIndex(_ word: UInt64, count: Int) -> Int?? {
        guard word != 0 else { return .some(nil) }
        guard word <= UInt64(count), let index = Int(exactly: word - 1) else { return nil }
        return .some(index)
    }

    private static func appendLength(_ value: Int, to bytes: inout [UInt8]) -> Bool {
        guard value >= 0, value <= Int(UInt32.max) else { return false }
        appendLE32(UInt32(value), to: &bytes)
        return true
    }

    private static func appendFrame(_ text: String, to bytes: inout [UInt8]) -> Bool {
        let frame = Array(text.utf8)
        guard appendLength(frame.count, to: &bytes) else { return false }
        bytes.append(contentsOf: frame)
        return true
    }

    private static func appendLE32(_ value: UInt32, to bytes: inout [UInt8]) {
        for shift in stride(from: 0, to: 32, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }
}

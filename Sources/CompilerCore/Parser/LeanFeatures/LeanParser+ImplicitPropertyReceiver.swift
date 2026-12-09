extension LeanParser {
    enum ImplicitPropertyReceiverCandidate: UInt8 {
        case backingFieldOwner = 0
        case extensionReceiver = 1
        case nominalOwner = 2
        case capturedOwner = 3
        case capturedSubtype = 4
        case objectLiteralCapture = 5
        case inheritedCompanion = 6
        case activeReceiver = 7
    }

    private typealias Probe = (ImplicitPropertyReceiverCandidate) -> Bool
    private typealias ReceiverProbe = @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias ReceiverSelector = @convention(c) (UnsafeRawPointer, ReceiverProbe) -> UInt64

    private static let implicitPropertyReceiverEntry = featureSymbol(
        "kswiftk_lean_parser_select_implicit_property_receiver", as: ReceiverSelector.self
    )

    private static let probeImplicitPropertyReceiver: ReceiverProbe = { context, rawCandidate in
        guard let candidate = ImplicitPropertyReceiverCandidate(rawValue: rawCandidate) else {
            preconditionFailure("Invalid Lean implicit property receiver candidate")
        }
        return context.assumingMemoryBound(to: Probe.self).pointee(candidate) ? 1 : 0
    }

    static func selectImplicitPropertyReceiver<Receiver>(
        _ resolve: (ImplicitPropertyReceiverCandidate) -> Receiver?
    ) -> Receiver? {
        guard let entry = implicitPropertyReceiverEntry else {
            preconditionFailure("Missing Lean implicit property receiver selector")
        }
        return withoutActuallyEscaping(resolve) { resolve in
            var selected: Receiver?
            let probe: Probe = { candidate in
                selected = resolve(candidate)
                return selected != nil
            }
            let status = withUnsafePointer(to: probe) { context in
                entry(UnsafeRawPointer(context), probeImplicitPropertyReceiver)
            }
            precondition(status == (selected == nil ? 0 : 1), "Lean implicit property receiver selection failed")
            return selected
        }
    }
}

extension LeanParser {
    enum JVMContextQuery: Equatable {
        case boundReceiver
        case local(Int)
        case implicit(Int)
    }

    enum JVMContextResolution<Value> {
        case found(Value)
        case missing
        case unavailable
    }

    private typealias ProbeJVMContext = @convention(c) (UnsafeMutableRawPointer, UInt8, Int) -> UInt8
    private typealias JVMContextResolutionEntry = @convention(c) (
        UnsafeMutableRawPointer, ProbeJVMContext, UInt8, Int, Int
    ) -> UInt64

    private static let jvmContextResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_jvm_context_resolution", as: JVMContextResolutionEntry.self
    )

    private final class JVMContextProbe {
        let matches: (JVMContextQuery) -> Bool

        init(matches: @escaping (JVMContextQuery) -> Bool) {
            self.matches = matches
        }
    }

    static func resolveJVMContextArgument<Value>(
        hasBoundSymbol: Bool,
        scopeCount: Int,
        implicitCount: Int,
        candidate: @escaping (JVMContextQuery) -> Value?
    ) -> JVMContextResolution<Value> {
        guard let resolve = jvmContextResolutionEntry else { return .unavailable }
        var matched: Value?
        let probe = JVMContextProbe { query in
            guard let value = candidate(query) else { return false }
            matched = value
            return true
        }
        let status = withExtendedLifetime(probe) {
            resolve(Unmanaged.passUnretained(probe).toOpaque(), { state, kind, index in
                let probe = Unmanaged<JVMContextProbe>.fromOpaque(state).takeUnretainedValue()
                let query: JVMContextQuery
                switch kind {
                case 0: query = .boundReceiver
                case 1: query = .local(index)
                case 2: query = .implicit(index)
                default: return 0
                }
                return probe.matches(query) ? 1 : 0
            }, hasBoundSymbol ? 1 : 0, scopeCount, implicitCount)
        }
        if status == 0 { return .missing }
        guard status == 1, let matched else { return .unavailable }
        return .found(matched)
    }
}

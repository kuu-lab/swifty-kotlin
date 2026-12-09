extension LeanParser {
    private typealias EmitProjectedReceiverVariance = @convention(c) (
        UnsafeMutableRawPointer, UnsafePointer<CChar>
    ) -> Void

    private typealias LoadProjectedReceiverVariance = @convention(c) (
        UnsafeMutableRawPointer, EmitProjectedReceiverVariance
    ) -> Void

    static func projectedReceiverVariancePolicy() -> ProjectedReceiverVariancePolicy? {
        guard let load = featureSymbol(
            "kswiftk_lean_parser_projected_receiver_variance",
            as: LoadProjectedReceiverVariance.self
        ) else {
            return nil
        }
        var policy: ProjectedReceiverVariancePolicy?
        withUnsafeMutablePointer(to: &policy) { state in
            load(state) { state, rules in
                state.assumingMemoryBound(to: ProjectedReceiverVariancePolicy?.self).pointee =
                    ProjectedReceiverVariancePolicy(serialized: String(cString: rules))
            }
        }
        return policy
    }
}

extension LeanParser {
    static func coroutineStartRuntimeSymbols(
        entry: String?, isAsync: Bool
    ) -> (zeroArg: String, withCont: String) {
        guard let plan = runScan(CoroutineStartRuntimeInput(
            entry: Array((entry ?? "").utf8),
            isAsync: isAsync
        )) else {
            preconditionFailure("Lean coroutine start runtime selection is unavailable")
        }
        switch plan.pairTag {
        case 0: return ("kk_kxmini_launch", "kk_kxmini_launch_with_cont")
        case 1: return ("kk_kxmini_launch_lazy", "kk_kxmini_launch_lazy_with_cont")
        case 2: return ("kk_kxmini_launch_undispatched", "kk_kxmini_launch_undispatched_with_cont")
        case 3: return ("kk_kxmini_async", "kk_kxmini_async_with_cont")
        case 4: return ("kk_kxmini_async_lazy", "kk_kxmini_async_lazy_with_cont")
        case 5: return ("kk_kxmini_async_undispatched", "kk_kxmini_async_undispatched_with_cont")
        case 6: return ("kk_kxmini_async_atomic", "kk_kxmini_async_atomic_with_cont")
        default: preconditionFailure("Invalid Lean coroutine start runtime pair \(plan.pairTag)")
        }
    }
}

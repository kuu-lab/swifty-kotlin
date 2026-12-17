import Foundation

package enum LeanLSPCodeActionSourceRoute {
    package enum Selection: Equatable {
        case none, explicitEdits, insertOverride, removeConst
    }

    package static func select(code: String, hasExplicitEdits: Bool) -> Selection {
        let result = requireLeanResult(LeanParser.runScan(LSPCodeActionSourceRouteInput(
            code: Array(code.precomposedStringWithCanonicalMapping.utf8),
            hasExplicitEdits: hasExplicitEdits
        )))
        switch result.route {
        case .none: return .none
        case .explicitEdits: return .explicitEdits
        case .insertOverride: return .insertOverride
        case .removeConst: return .removeConst
        }
    }
}

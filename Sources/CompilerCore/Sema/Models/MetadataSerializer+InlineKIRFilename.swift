import Foundation

extension String {
    package var fnv1a64Hash: UInt64 {
        StableFNV1a64.digest(self)
    }
}

extension MetadataEncoder {
    package static func inlineKIRFileName(for mangledName: String) -> String {
        let safePattern = "^[A-Za-z0-9_-]+$"
        let isSafe = mangledName.range(of: safePattern, options: .regularExpression) != nil
        if isSafe && mangledName.count <= 64 {
            return "\(mangledName).kirbin"
        }
        return "\(mangledName.fnv1a64Hash).kirbin"
    }
}

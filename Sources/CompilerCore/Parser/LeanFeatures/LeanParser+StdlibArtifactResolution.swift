import Foundation

package enum LeanStdlibExplicitArtifactStatus {
    case absent
    case pending
    case valid
    case invalid
}

package enum LeanStdlibPackagedArtifactStatus {
    case missing
    case invalid
    case valid
}

package enum LeanStdlibCacheDirectoryStatus {
    case pending
    case available
    case unavailable
}

package enum LeanStdlibArtifactResolutionAction: Equatable {
    case invalidInput
    case inspectExplicit
    case useExplicit
    case rejectExplicit
    case loadPackagedCandidates
    case inspectPackaged(Int)
    case usePackaged(Int)
    case resolveCacheDirectory
    case buildFromCache
    case cacheUnavailable
}

package enum LeanStdlibArtifactResolutionPlanner {
    package static func candidateRelativePaths(profile: StdlibProfile) -> [String] {
        let profileCode: UInt64 = profile == .full ? 0 : 1
        return requireLeanResult(LeanParser.stdlibArtifactCandidatePaths(profileCode: profileCode))
    }

    package static func nextAction(
        explicitStatus: LeanStdlibExplicitArtifactStatus,
        candidateCount: Int?,
        packageStatuses: [LeanStdlibPackagedArtifactStatus],
        cacheStatus: LeanStdlibCacheDirectoryStatus
    ) -> LeanStdlibArtifactResolutionAction {
        let result = requireLeanResult(LeanParser.stdlibArtifactResolutionAction(
            explicitStatus: statusCode(explicitStatus),
            candidateCount: candidateCount,
            packageStatuses: packageStatuses.map(statusCode),
            cacheStatus: statusCode(cacheStatus)
        ))
        guard result.count == 2,
              result[0] <= 9,
              result[1] <= UInt64(Int.max)
        else { return .invalidInput }
        let index = Int(result[1])
        switch result[0] {
        case 0: return .invalidInput
        case 1: return .inspectExplicit
        case 2: return .useExplicit
        case 3: return .rejectExplicit
        case 4: return .loadPackagedCandidates
        case 5: return .inspectPackaged(index)
        case 6: return .usePackaged(index)
        case 7: return .resolveCacheDirectory
        case 8: return .buildFromCache
        case 9: return .cacheUnavailable
        default: return .invalidInput
        }
    }

    private static func statusCode(_ status: LeanStdlibExplicitArtifactStatus) -> UInt64 {
        switch status {
        case .absent: 0
        case .pending: 1
        case .valid: 2
        case .invalid: 3
        }
    }

    private static func statusCode(_ status: LeanStdlibPackagedArtifactStatus) -> UInt64 {
        switch status {
        case .missing: 0
        case .invalid: 1
        case .valid: 2
        }
    }

    private static func statusCode(_ status: LeanStdlibCacheDirectoryStatus) -> UInt64 {
        switch status {
        case .pending: 0
        case .available: 1
        case .unavailable: 2
        }
    }
}

extension LeanParser {
    private static let stdlibArtifactCandidatePathsEntry = featureSymbol(
        "kswiftk_lean_parser_stdlib_artifact_candidate_paths", as: WordPlan.self
    )
    private static let stdlibArtifactResolutionEntry = featureSymbol(
        "kswiftk_lean_parser_stdlib_artifact_resolution", as: WordPlan.self
    )

    static func stdlibArtifactCandidatePaths(profileCode: UInt64) -> [String]? {
        guard profileCode <= 1, let entry = stdlibArtifactCandidatePathsEntry else { return nil }
        let input: [UInt64] = [profileCode]
        var output = [UInt64](repeating: 0, count: 512)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written != UInt64.max,
              written >= 1,
              written <= UInt64(output.count),
              output[0] == 6
        else { return nil }

        let count = Int(written)
        var offset = 1
        var paths: [String] = []
        paths.reserveCapacity(6)
        for _ in 0 ..< 6 {
            guard offset < count, output[offset] <= UInt64(Int.max) else { return nil }
            let byteCount = Int(output[offset])
            offset += 1
            guard byteCount <= count - offset else { return nil }
            var bytes: [UInt8] = []
            bytes.reserveCapacity(byteCount)
            for index in offset ..< offset + byteCount {
                guard output[index] <= 255 else { return nil }
                bytes.append(UInt8(output[index]))
            }
            offset += byteCount
            paths.append(String(decoding: bytes, as: UTF8.self))
        }
        guard offset == count else { return nil }
        return paths
    }

    static func stdlibArtifactResolutionAction(
        explicitStatus: UInt64,
        candidateCount: Int?,
        packageStatuses: [UInt64],
        cacheStatus: UInt64
    ) -> [UInt64]? {
        guard explicitStatus <= 3,
              cacheStatus <= 2,
              packageStatuses.count <= 6,
              packageStatuses.allSatisfy({ $0 <= 2 }),
              candidateCount.map({ 0 ... 6 ~= $0 && packageStatuses.count <= $0 }) ?? packageStatuses.isEmpty
        else { return nil }
        let countWord = candidateCount.map(UInt64.init) ?? UInt64.max
        let input: [UInt64] = [
            explicitStatus,
            cacheStatus,
            countWord,
            UInt64(packageStatuses.count),
        ] + packageStatuses
        guard let entry = stdlibArtifactResolutionEntry else { return nil }
        var output = [UInt64](repeating: UInt64.max, count: 2)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written == 2, output[0] <= 9 else { return nil }
        return output
    }
}

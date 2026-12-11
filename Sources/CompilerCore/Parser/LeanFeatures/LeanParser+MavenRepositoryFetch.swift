extension LeanParser {
    enum MavenRepositoryCacheDecision: UInt64 {
        case returnCached = 0
        case returnMissing = 1
        case rejectOffline = 2
        case searchRepositories = 3
    }

    enum MavenRepositorySearchDecision: UInt64 {
        case tryRepository = 0
        case storeArtifact = 1
        case markMissing = 2
        case returnMissing = 3
    }

    private typealias MavenRepositoryCache = @convention(c) (UInt8, UInt8, UInt8) -> UInt64
    private typealias MavenRepositorySearch = @convention(c) (UInt8, UInt8, UnsafePointer<UInt8>?, Int) -> UInt64

    private static let mavenRepositoryCacheEntry = featureSymbol(
        "kswiftk_lean_maven_repository_cache", as: MavenRepositoryCache.self
    )
    private static let mavenRepositorySearchEntry = featureSymbol(
        "kswiftk_lean_maven_repository_search", as: MavenRepositorySearch.self
    )

    static func mavenRepositoryCache(
        hasArtifact: Bool, hasMarker: Bool, offline: Bool
    ) -> MavenRepositoryCacheDecision? {
        guard let decide = mavenRepositoryCacheEntry else { return nil }
        return MavenRepositoryCacheDecision(rawValue: decide(hasArtifact ? 1 : 0, hasMarker ? 1 : 0, offline ? 1 : 0))
    }

    static func mavenRepositorySearch(
        found: Bool, hasNext: Bool, suffix: [UInt8]
    ) -> MavenRepositorySearchDecision? {
        guard let decide = mavenRepositorySearchEntry else { return nil }
        return suffix.withUnsafeBufferPointer { bytes in
            MavenRepositorySearchDecision(rawValue: decide(
                found ? 1 : 0, hasNext ? 1 : 0, bytes.baseAddress, bytes.count
            ))
        }
    }
}

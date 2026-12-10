import Foundation

public enum StdlibProfile: String, CaseIterable, Sendable {
    case full
    case minimal

    /// Package prefixes excluded from the minimal profile. A prefix covers
    /// the package itself and every nested package.
    ///
    /// Everything in the compiler's default-import set
    /// (`makeDefaultImportPackages`) and every package a kept source
    /// depends on stays in — e.g. `kotlinx.io` (behind `kotlin.io` file
    /// streams), `kotlinx.cinterop` and `platform.*` (`kotlinx.io` Apple sources),
    /// `kotlin.concurrent` (atomics behind coroutines and `kotlin.native.concurrent`),
    /// `kotlin.experimental` (`@OptIn` on collection sources), `kotlin.io.encoding`
    /// (`kotlinx.io.bytestring`), `kotlin.js`, `java.net` (`java.nio.file.Path`),
    /// `java.nio`/`java.math`, `kotlin.uuid` (`java.util.UUID`),
    /// `java.security` (`java.util.UUID.nameUUIDFromBytes` digests through
    /// `MessageDigest`), and `kotlinx.atomicfu.locks` (the retained
    /// `java.util.concurrent` implementations).
    /// When a kept source starts depending on an excluded package the
    /// stdlib-only build fails, which is the signal to update the exclusion
    /// rule so that dependency remains in the profile.
    /// An exact-package exclusion keeps required child packages visible.
    static let minimalExcludedExactPackages: Set<String> = [
        "kotlinx.atomicfu",
    ]

    static let minimalExcludedPackagePrefixes: [String] = [
        "kotlinx.coroutines",
        "kotlinx.serialization",
        "kswiftk.atomicfu",
        "kotlin.test",
        "kotlin.io.path",
        "java.sql",
        "java.text",
    ]

    public var artifactFileName: String {
        guard let fileName = LeanStdlibArtifactResolutionPlanner.candidateRelativePaths(profile: self).first else {
            preconditionFailure("Lean did not return a stdlib artifact filename.")
        }
        return fileName
    }

    public func includes(package: String) -> Bool {
        let profile: UInt8 = self == .full ? 0 : 1
        let decisions = requireLeanResult(LeanParser.stdlibPackageInclusions(
            profile: profile,
            exactExcluded: Self.minimalExcludedExactPackages.sorted(),
            prefixExcluded: Self.minimalExcludedPackagePrefixes,
            packages: [package]
        ))
        return decisions[0]
    }

    public static func isExcludedFromMinimal(package: String) -> Bool {
        !minimal.includes(package: package)
    }

    func includes(source contents: Data) -> Bool {
        sourcePackage(in: contents).includes
    }

    static func declaredPackage(in contents: Data) -> String {
        full.sourcePackage(in: contents).package
    }

    private func sourcePackage(in contents: Data) -> (package: String, includes: Bool) {
        requireLeanResult(LeanParser.stdlibSourcePackage(
            profile: self == .full ? 0 : 1,
            exactExcluded: self == .full ? [] : Self.minimalExcludedExactPackages.sorted(),
            prefixExcluded: self == .full ? [] : Self.minimalExcludedPackagePrefixes,
            contents: contents
        ))
    }
}

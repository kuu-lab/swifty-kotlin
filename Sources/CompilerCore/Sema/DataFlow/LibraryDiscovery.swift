import Foundation

/// Uses a custom `init(from:)` that wraps each field in `try?` so that a type
/// mismatch in one field (e.g. `"compilerVersion": 123` instead of a string)
/// results in `nil` for that field rather than rejecting the entire manifest.
/// This preserves the per-field-lenient behavior of the old `JSONSerialization`
/// approach, letting `validateManifestSchema` handle each case with appropriate
/// diagnostics.
package struct LibraryManifest: Decodable {
    package let formatVersion: Int?
    let moduleName: String?
    package let libraryKind: String?
    private let hasExplicitLibraryKind: Bool

    /// The current ordinary project writer omits libraryKind. Unknown or
    /// malformed explicit kinds must not confer project-provider authority.
    package var isCurrentProjectArtifact: Bool {
        formatVersion == 2 && sourceVarargStorageABI == "array-v1"
            && !hasExplicitLibraryKind && moduleName?.isEmpty == false
    }
    package let stdlibManifestHash: String?
    let stdlibProfile: String?
    let kotlinLanguageVersion: String?
    package let target: String?
    package let compilerVersion: String?
    let sourceVarargStorageABI: String?
    let metadata: String?
    package let inlineKIRDir: String?
    let bundledMemberIndex: String?
    let precomputedSyntheticStubs: Bool?
    let precomputedReflectionRecords: Bool?
    let topLevelInitializerLinkName: String?
    let runtimeReflectionMetadataScope: String?
    package let prelinkedObject: String?
    package let prelinkedObjectIncludesRuntime: Bool?
    package let prelinkedCompilerVersion: String?
    package let prelinkedFormatVersion: Int?
    package let prelinkedRuntimeFingerprint: String?
    package let prelinkedLinkPlanKey: String?
    package let objects: [String]?
    package let hasNativeStdlibABI: Bool
    package let nativeStdlibABIDigest: String?
    package let nativePrelinkedObjectDigest: String?
    private let recordedNativeStdlibSymbols: [String]?
    package var requiredNativeStdlibSymbols: [String]? {
        isCurrentProjectArtifact ? recordedNativeStdlibSymbols : nil
    }

    private enum CodingKeys: String, CodingKey {
        case formatVersion, moduleName, libraryKind, stdlibManifestHash, stdlibProfile
        case kotlinLanguageVersion, target
        case sourceVarargStorageABI
        case compilerVersion, metadata, inlineKIRDir, bundledMemberIndex
        case precomputedSyntheticStubs, precomputedReflectionRecords
        case topLevelInitializerLinkName, objects, requiredNativeStdlibSymbols, nativeStdlibABI
        case nativePrelinkedObjectDigest
        case runtimeReflectionMetadataScope, prelinkedObject, prelinkedObjectIncludesRuntime
        case prelinkedCompilerVersion, prelinkedFormatVersion, prelinkedRuntimeFingerprint, prelinkedLinkPlanKey
    }

    package init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try? container.decodeIfPresent(Int.self, forKey: .formatVersion)
        moduleName = try? container.decodeIfPresent(String.self, forKey: .moduleName)
        hasExplicitLibraryKind = container.contains(.libraryKind)
        libraryKind = try? container.decodeIfPresent(String.self, forKey: .libraryKind)
        stdlibManifestHash = try? container.decodeIfPresent(String.self, forKey: .stdlibManifestHash)
        stdlibProfile = try? container.decodeIfPresent(String.self, forKey: .stdlibProfile)
        kotlinLanguageVersion = try? container.decodeIfPresent(String.self, forKey: .kotlinLanguageVersion)
        target = try? container.decodeIfPresent(String.self, forKey: .target)
        compilerVersion = try? container.decodeIfPresent(String.self, forKey: .compilerVersion)
        sourceVarargStorageABI = try? container.decodeIfPresent(String.self, forKey: .sourceVarargStorageABI)
        metadata = try? container.decodeIfPresent(String.self, forKey: .metadata)
        inlineKIRDir = try? container.decodeIfPresent(String.self, forKey: .inlineKIRDir)
        bundledMemberIndex = try? container.decodeIfPresent(String.self, forKey: .bundledMemberIndex)
        precomputedSyntheticStubs = try? container.decodeIfPresent(Bool.self, forKey: .precomputedSyntheticStubs)
        precomputedReflectionRecords = try? container.decodeIfPresent(Bool.self, forKey: .precomputedReflectionRecords)
        topLevelInitializerLinkName = try? container.decodeIfPresent(String.self, forKey: .topLevelInitializerLinkName)
        runtimeReflectionMetadataScope = try? container.decodeIfPresent(String.self, forKey: .runtimeReflectionMetadataScope)
        prelinkedObject = try? container.decodeIfPresent(String.self, forKey: .prelinkedObject)
        prelinkedObjectIncludesRuntime = try? container.decodeIfPresent(Bool.self, forKey: .prelinkedObjectIncludesRuntime)
        prelinkedCompilerVersion = try? container.decodeIfPresent(String.self, forKey: .prelinkedCompilerVersion)
        prelinkedFormatVersion = try? container.decodeIfPresent(Int.self, forKey: .prelinkedFormatVersion)
        prelinkedRuntimeFingerprint = try? container.decodeIfPresent(String.self, forKey: .prelinkedRuntimeFingerprint)
        prelinkedLinkPlanKey = try? container.decodeIfPresent(String.self, forKey: .prelinkedLinkPlanKey)
        objects = try? container.decodeIfPresent([String].self, forKey: .objects)
        hasNativeStdlibABI = container.contains(.nativeStdlibABI)
        nativeStdlibABIDigest = try? container.decodeIfPresent(String.self, forKey: .nativeStdlibABI)
        nativePrelinkedObjectDigest = try? container.decodeIfPresent(String.self, forKey: .nativePrelinkedObjectDigest)
        recordedNativeStdlibSymbols = try? container.decodeIfPresent([String].self, forKey: .requiredNativeStdlibSymbols)
    }
}

extension DataFlowSemaPhase {
    func discoverLibraryDirectories(searchPaths: [String]) -> [String] {
        let fm = FileManager.default
        var ordered: [String] = []
        var seen: Set<String> = []
        for rawPath in searchPaths {
            let path = URL(fileURLWithPath: rawPath).path
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDirectory) else {
                continue
            }
            if path.hasSuffix(".kklib") {
                guard isDirectory.boolValue else { continue }
                if seen.insert(path).inserted {
                    ordered.append(path)
                }
                continue
            }
            if path.hasSuffix(".klib") {
                if seen.insert(path).inserted {
                    ordered.append(path)
                }
                continue
            }
            guard isDirectory.boolValue else {
                continue
            }
            guard let entries = try? fm.contentsOfDirectory(atPath: path) else {
                continue
            }
            for entry in entries where entry.hasSuffix(".kklib") || entry.hasSuffix(".klib") {
                let fullPath = URL(fileURLWithPath: path).appendingPathComponent(entry).path
                var entryIsDirectory: ObjCBool = false
                guard fm.fileExists(atPath: fullPath, isDirectory: &entryIsDirectory) else {
                    continue
                }
                if entry.hasSuffix(".kklib"), !entryIsDirectory.boolValue {
                    continue
                }
                if seen.insert(fullPath).inserted {
                    ordered.append(fullPath)
                }
            }
        }
        return ordered
    }

    func resolveLibraryManifestInfo(
        libraryDir: String,
        currentTarget: TargetTriple,
        diagnostics: DiagnosticEngine,
        phaseTimer: PhaseTimer? = nil,
        isStdlibArtifact: Bool = false
    ) -> LibraryManifestInfo {
        let libName = URL(fileURLWithPath: libraryDir).lastPathComponent
        let libraryRoot = URL(fileURLWithPath: libraryDir).resolvingSymlinksInPath().standardizedFileURL
        let manifestURL = libraryRoot.appendingPathComponent("manifest.json")
            .resolvingSymlinksInPath()
            .standardizedFileURL

        func invalid(_ code: String, _ message: String, metadataPath: @autoclosure () -> String) -> LibraryManifestInfo {
            diagnostics.error(code, message, range: nil)
            return LibraryManifestInfo(
                metadataPath: metadataPath(), inlineKIRDir: nil, moduleName: nil, isValid: false
            )
        }

        guard CompilerFileSystem.isCanonicalPathContained(manifestURL, in: libraryRoot) else {
            return invalid(
                "KSWIFTK-LIB-0018", "Manifest path escapes library directory \(libName)",
                metadataPath: libraryRoot.appendingPathComponent("metadata.bin").path
            )
        }
        guard CompilerFileSystem.isRegularFile(at: manifestURL) else {
            return invalid(
                "KSWIFTK-LIB-0015", "Missing or invalid manifest.json in \(libName); library cannot be loaded",
                metadataPath: libraryRoot.appendingPathComponent("metadata.bin").path
            )
        }

        guard let manifestData = try? Data(contentsOf: manifestURL) else {
            return invalid(
                "KSWIFTK-LIB-0015", "Missing manifest.json in \(libName); library cannot be loaded",
                metadataPath: URL(fileURLWithPath: libraryDir).appendingPathComponent("metadata.bin").path
            )
        }

        let manifest: LibraryManifest
        do {
            manifest = try JSONDecoder().decode(LibraryManifest.self, from: manifestData)
        } catch {
            return invalid(
                "KSWIFTK-LIB-0015", "Invalid JSON in \(libName)/manifest.json: \(error.localizedDescription)",
                metadataPath: URL(fileURLWithPath: libraryDir).appendingPathComponent("metadata.bin").path
            )
        }

        let schema = withSubPhaseTiming("manifestSchema", timer: phaseTimer) {
            validateManifestSchema(
                manifest: manifest,
                libraryName: libName,
                currentTarget: currentTarget,
                diagnostics: diagnostics,
                phaseTimer: phaseTimer,
                isStdlibArtifact: isStdlibArtifact
            )
        }

        func libraryPath(_ relativePath: String?) -> String? {
            guard let relativePath, !relativePath.isEmpty else { return nil }
            return URL(fileURLWithPath: libraryDir).appendingPathComponent(relativePath).path
        }

        let metadataPath: String
        if let path = libraryPath(manifest.metadata) {
            metadataPath = path
        } else {
            diagnostics.warning(
                "KSWIFTK-LIB-0016",
                "Missing 'metadata' field in \(libName)/manifest.json; defaulting to metadata.bin",
                range: nil
            )
            metadataPath = URL(fileURLWithPath: libraryDir).appendingPathComponent("metadata.bin").path
        }
        let inlineKIRDir = libraryPath(manifest.inlineKIRDir)
        let bundledMemberIndexPath = libraryPath(manifest.bundledMemberIndex)
        let resolvedManifestPaths = withSubPhaseTiming("manifestPathResolution", timer: phaseTimer) {
            (
                metadata: URL(fileURLWithPath: metadataPath).resolvingSymlinksInPath().standardizedFileURL,
                inlineKIR: inlineKIRDir.map {
                    URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL
                },
                memberIndex: bundledMemberIndexPath.map {
                    URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL
                }
            )
        }

        let pathsAreValid = withSubPhaseTiming("manifestPathValidation", timer: phaseTimer) {
            validateManifestPaths(
                manifest: manifest,
                libraryDir: libraryDir,
                libraryRoot: libraryRoot,
                currentTarget: currentTarget,
                metadataURL: resolvedManifestPaths.metadata,
                inlineKIRDirURL: resolvedManifestPaths.inlineKIR,
                bundledMemberIndexURL: resolvedManifestPaths.memberIndex,
                diagnostics: diagnostics,
                isStdlibArtifact: isStdlibArtifact
            )
        }

        let sourceABIIsCurrent = manifest.sourceVarargStorageABI == "array-v1"
        if schema.isValid && pathsAreValid && !sourceABIIsCurrent {
            diagnostics.error(
                "KSWIFTK-LIB-0034",
                "Unsupported project library source storage ABI; rebuild the library with this compiler.",
                range: nil
            )
        }

        return LibraryManifestInfo(
            metadataPath: resolvedManifestPaths.metadata.path,
            inlineKIRDir: resolvedManifestPaths.inlineKIR?.path,
            bundledMemberIndexPath: resolvedManifestPaths.memberIndex?.path,
            moduleName: manifest.moduleName,
            isValid: schema.isValid && pathsAreValid && sourceABIIsCurrent,
            topLevelInitializerLinkName: manifest.topLevelInitializerLinkName,
            isCurrentProjectArtifact: manifest.isCurrentProjectArtifact,
            runtimeReflectionMetadataScope: isStdlibArtifact
                && (manifest.objects?.isEmpty == false || currentTarget.isWasm)
                ? manifest.runtimeReflectionMetadataScope
                : nil,
            hasPrecomputedSyntheticStubs: manifest.precomputedSyntheticStubs == true,
            hasPrecomputedReflectionRecords: manifest.precomputedReflectionRecords == true,
            stdlibProfile: schema.stdlibProfile
        )
    }

    private func validateManifestSchema(
        manifest: LibraryManifest,
        libraryName: String,
        currentTarget: TargetTriple,
        diagnostics: DiagnosticEngine,
        phaseTimer: PhaseTimer?,
        isStdlibArtifact: Bool
    ) -> LeanParser.LibraryManifestSchema {
        let currentTargetString = "\(currentTarget.arch)-\(currentTarget.vendor)-\(currentTarget.os)"
        let schema = requireLeanResult(LeanParser.libraryManifestSchema(
            manifest,
            currentTarget: currentTargetString,
            isStdlibArtifact: isStdlibArtifact
        ) { profile in
            withSubPhaseTiming("manifestStdlibHash", timer: phaseTimer) {
                BundledStdlib.manifestHash(profile: profile, forWasmTarget: currentTarget.isWasm)
            }
        })
        let manifestPath = "\(libraryName)/manifest.json"
        for issue in schema.issues {
            let (code, message): (String, String) = switch issue.kind {
            case .missingFormatVersion:
                ("KSWIFTK-LIB-0010", "Missing or invalid 'formatVersion' in \(manifestPath)")
            case .unsupportedFormatVersion:
                ("KSWIFTK-LIB-0010", "Unsupported formatVersion \(manifest.formatVersion.map(String.init) ?? "") in \(manifestPath) (expected 2; rebuild the library with a compatible compiler)")
            case .missingModuleName:
                ("KSWIFTK-LIB-0011", "Missing 'moduleName' in \(manifestPath)")
            case .emptyModuleName:
                ("KSWIFTK-LIB-0011", "Empty 'moduleName' in \(manifestPath)")
            case .missingLanguageVersion:
                ("KSWIFTK-LIB-0012", "Missing 'kotlinLanguageVersion' in \(manifestPath)")
            case .unsupportedLanguageVersion:
                ("KSWIFTK-LIB-0012", "Unsupported kotlinLanguageVersion '\(manifest.kotlinLanguageVersion ?? "")' in \(manifestPath) (expected one of: 2.3.10, 2.4.20)")
            case .missingLibraryTarget:
                ("KSWIFTK-LIB-0013", "Missing 'target' in \(manifestPath); skipping compatibility check")
            case .missingStdlibTarget:
                ("KSWIFTK-LIB-0013", "Missing 'target' in stdlib artifact \(manifestPath)")
            case .targetMismatch:
                ("KSWIFTK-LIB-0013", "Library \(libraryName) targets '\(manifest.target ?? "")' but current compilation targets '\(currentTargetString)'")
            case .wrongStdlibKind:
                ("KSWIFTK-LIB-0021", "Stdlib artifact \(libraryName) must have libraryKind 'stdlib', found '\(manifest.libraryKind ?? "")'")
            case .unknownStdlibProfile:
                ("KSWIFTK-LIB-0035", "Stdlib artifact \(libraryName) declares unknown stdlibProfile '\(manifest.stdlibProfile ?? "")'")
            case .missingStdlibHash:
                ("KSWIFTK-LIB-0022", "Stdlib artifact \(libraryName) is missing 'stdlibManifestHash'")
            case .stdlibHashMismatch:
                ("KSWIFTK-LIB-0022", "Stdlib artifact \(libraryName) manifest hash '\(manifest.stdlibManifestHash ?? "")' does not match compiler bundled stdlib hash '\(schema.expectedHash ?? "")'")
            case .emptyCompilerVersion:
                ("KSWIFTK-LIB-0017", "Empty 'compilerVersion' in \(manifestPath)")
            }
            diagnostics.emit(Diagnostic(
                severity: issue.severity,
                code: code,
                message: message,
                primaryRange: nil,
                secondaryRanges: []
            ))
        }
        return schema
    }

    private func validateManifestPaths(
        manifest: LibraryManifest,
        libraryDir: String,
        libraryRoot: URL,
        currentTarget: TargetTriple,
        metadataURL: URL,
        inlineKIRDirURL: URL?,
        bundledMemberIndexURL: URL?,
        diagnostics: DiagnosticEngine,
        isStdlibArtifact: Bool
    ) -> Bool {
        let fm = FileManager.default
        let libName = URL(fileURLWithPath: libraryDir).lastPathComponent
        var isValid = true

        func fail(_ code: String, _ message: String) {
            diagnostics.error(code, message, range: nil)
            isValid = false
        }

        func reportManifestPathIssue(_ message: String) {
            if isStdlibArtifact {
                fail("KSWIFTK-LIB-0014", message)
            } else {
                diagnostics.warning("KSWIFTK-LIB-0014", message, range: nil)
            }
        }

        if !CompilerFileSystem.isCanonicalPathContained(metadataURL, in: libraryRoot) {
            fail(
                "KSWIFTK-LIB-0018",
                "Metadata path '\(metadataURL.path)' escapes library directory \(libName)"
            )
        } else if !CompilerFileSystem.isRegularFile(at: metadataURL) {
            fail(
                "KSWIFTK-LIB-0014",
                "Metadata file is missing or is not a regular file at '\(metadataURL.path)' referenced by \(libName)/manifest.json"
            )
        }

        if isStdlibArtifact {
            if !currentTarget.isWasm, manifest.objects == nil || manifest.objects!.isEmpty {
                fail(
                    "KSWIFTK-LIB-0014",
                    "Stdlib artifact \(libName) has no 'objects' in manifest.json"
                )
            }
            if inlineKIRDirURL == nil {
                fail(
                    "KSWIFTK-LIB-0014",
                    "Stdlib artifact \(libName) is missing 'inlineKIRDir'"
                )
            }
        }

        if let objectPaths = manifest.objects {
            for relativePath in objectPaths {
                let fullPath = URL(fileURLWithPath: libraryDir).appendingPathComponent(relativePath).path
                let resolvedObjURL = URL(fileURLWithPath: fullPath).resolvingSymlinksInPath().standardizedFileURL
                if !CompilerFileSystem.isCanonicalPathContained(resolvedObjURL, in: libraryRoot) {
                    fail(
                        "KSWIFTK-LIB-0018",
                        "Object path '\(relativePath)' escapes library directory \(libName)"
                    )
                } else if !CompilerFileSystem.isRegularFile(at: resolvedObjURL) {
                    reportManifestPathIssue(
                        "Object file is missing or is not a regular file at '\(relativePath)' referenced by \(libName)/manifest.json"
                    )
                }
            }
        }

        if let inlineDirURL = inlineKIRDirURL {
            if !CompilerFileSystem.isCanonicalPathContained(inlineDirURL, in: libraryRoot) {
                fail(
                    "KSWIFTK-LIB-0018",
                    "Inline KIR path '\(inlineDirURL.path)' escapes library directory \(libName)"
                )
            } else {
                var isDirectory: ObjCBool = false
                if !fm.fileExists(atPath: inlineDirURL.path, isDirectory: &isDirectory) {
                    reportManifestPathIssue(
                        "Inline KIR directory not found at '\(inlineDirURL.path)' referenced by \(libName)/manifest.json"
                    )
                } else if !isDirectory.boolValue {
                    reportManifestPathIssue(
                        "Inline KIR path '\(inlineDirURL.path)' is not a directory in \(libName)/manifest.json"
                    )
                }
            }
        }

        if let bundledMemberIndexURL {
            if !CompilerFileSystem.isCanonicalPathContained(bundledMemberIndexURL, in: libraryRoot) {
                fail(
                    "KSWIFTK-LIB-0018",
                    "Bundled member index path '\(bundledMemberIndexURL.path)' escapes library directory \(libName)"
                )
            } else if !CompilerFileSystem.isRegularFile(at: bundledMemberIndexURL) {
                reportManifestPathIssue(
                    "Bundled member index is missing or is not a regular file at '\(bundledMemberIndexURL.path)' referenced by \(libName)/manifest.json"
                )
            }
        }

        if manifest.precomputedSyntheticStubs == true {
            if !isStdlibArtifact {
                fail(
                    "KSWIFTK-LIB-0014",
                    "Only a stdlib artifact may declare precomputedSyntheticStubs"
                )
            }
            if bundledMemberIndexURL == nil {
                fail(
                    "KSWIFTK-LIB-0014",
                    "Stdlib artifact \(libName) declares precomputedSyntheticStubs without bundledMemberIndex"
                )
            }
        }

        if manifest.precomputedReflectionRecords == true,
           !currentTarget.isWasm,
           manifest.objects?.isEmpty != false
        {
            fail(
                "KSWIFTK-LIB-0014",
                "Library \(libName) declares precomputedReflectionRecords without object files"
            )
        }

        return isValid
    }

}

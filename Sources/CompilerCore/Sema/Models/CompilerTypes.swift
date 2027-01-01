import Foundation

public struct TargetTriple: Equatable, Sendable {
    public let arch: String
    public let vendor: String
    public let os: String
    public let osVersion: String?

    public init(arch: String, vendor: String, os: String, osVersion: String?) {
        self.arch = arch
        self.vendor = vendor
        self.os = os
        self.osVersion = osVersion
    }

    public static func hostDefault() -> TargetTriple {
        #if arch(arm64)
            let arch = "arm64"
        #elseif arch(x86_64)
            let arch = "x86_64"
        #else
            let arch = "arm64"
        #endif
        #if os(Linux)
            let linuxArch = arch == "arm64" ? "aarch64" : arch
            return TargetTriple(arch: linuxArch, vendor: "unknown", os: "linux-gnu", osVersion: nil)
        #else
            return TargetTriple(arch: arch, vendor: "apple", os: "macosx", osVersion: nil)
        #endif
    }

    /// Canonical spelling used in `.kklib` manifests and diagnostics for a
    /// WASI-hosted wasm32 target.
    public static let wasmWASI = TargetTriple(
        arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil
    )

    /// Canonical spelling for a JS/browser-hosted wasm32 target.
    public static let wasmJS = TargetTriple(
        arch: "wasm32", vendor: "unknown", os: "js", osVersion: nil
    )

    /// Whether this target describes a WebAssembly module (`wasm32`/`wasm64`).
    public var isWasm: Bool { arch.hasPrefix("wasm") }

    /// Whether this is a WASI-hosted wasm target (`wasi`, `wasi-p1`, `wasip1`...).
    public var isWASI: Bool {
        isWasm && (os == "wasi" || os.hasPrefix("wasip") || os.hasPrefix("wasi-"))
    }

    /// Whether this is a JS/browser-hosted wasm target (`js` OS tag).
    public var isWasmJS: Bool { isWasm && os == "js" }
}

public enum OptimizationLevel: Int {
    case O0
    case O1
    case O2
    case O3
}

/// A supported JVM bytecode target. JVM classfile versions start at 52 for
/// Java 8 and advance by one for each subsequent Java release.
public enum JVMTarget: String, Equatable, Sendable {
    case java8 = "1.8"
    case java9 = "9"
    case java10 = "10"
    case java11 = "11"
    case java12 = "12"
    case java13 = "13"
    case java14 = "14"
    case java15 = "15"
    case java16 = "16"
    case java17 = "17"
    case java18 = "18"
    case java19 = "19"
    case java20 = "20"
    case java21 = "21"
    case java22 = "22"
    case java23 = "23"
    case java24 = "24"
    case java25 = "25"
    case java26 = "26"

    public var release: Int {
        self == .java8 ? 8 : Int(rawValue)!
    }

    public var classFileMajorVersion: UInt16 {
        UInt16(release + 44)
    }

    public var supportsJvmRecords: Bool { release >= 16 }
}

public enum EmitMode: String, Sendable {
    case executable
    case object
    case llvmIR
    case kirDump
    case library
    case jvmClass
    case jvmJar
    /// JVM bytecode packaged as DEX by the Android SDK `d8` tool. The output
    /// is a ZIP archive containing `classes*.dex` entries.
    case dex
    /// Signed Android APK: DEX plus a manifest/resources packaged by `aapt2`,
    /// aligned with `zipalign` and signed with `apksigner`.
    case apk

    /// Emit modes that run the JVM bytecode pipeline. `dex`/`apk` share the
    /// JVM frontend and classfile emission, then post-process with the
    /// Android SDK build-tools.
    public var isJVM: Bool {
        self == .jvmClass || self == .jvmJar || self == .dex || self == .apk
    }
}

/// Android SDK toolchain and packaging options, used by `--emit dex` and
/// `--emit apk`. All fields are optional; unset values fall back to SDK
/// auto-detection and the tools' own defaults.
public struct AndroidOptions: Equatable, Sendable {
    /// Explicit Android SDK root (`--android-sdk`). When nil, `ANDROID_HOME`,
    /// `ANDROID_SDK_ROOT`, and the platform default install location are tried.
    public var sdkPath: String?
    /// Build-tools version to use (`--android-build-tools`, e.g. "36.0.0").
    /// When nil, the newest installed version is selected.
    public var buildToolsVersion: String?
    /// Android platform API directory to take `android.jar` from
    /// (`--android-compile-sdk`, e.g. "36" or "37.0"). When nil, the newest
    /// installed platform is selected.
    public var compileSdk: String?
    /// Minimum Android API level passed to `d8 --min-api` and `aapt2
    /// --min-sdk-version` (`--android-min-api`).
    public var minAPI: Int?
    /// Path to `AndroidManifest.xml` (`--manifest`). Required for `apk`
    /// unless one is found at a conventional location.
    public var manifestPath: String?
    /// Resource directory compiled by `aapt2 compile` (`--android-res`).
    public var resourcePath: String?
    /// Assets directory packaged by `aapt2 link -A` (`--android-assets`).
    public var assetPath: String?
    /// Signing keystore (`--android-keystore`). Defaults to the debug
    /// keystore at `~/.android/debug.keystore`, which is generated with
    /// `keytool` when missing.
    public var keystorePath: String?
    /// Key alias inside the keystore (`--android-key-alias`).
    public var keyAlias: String?
    /// Keystore password (`--android-store-pass`).
    public var storePassword: String?
    /// Key password (`--android-key-pass`). Falls back to `storePassword`.
    public var keyPassword: String?
    /// Maven coordinates (`--android-dependency group:artifact:version`)
    /// resolved with their runtime closure and packaged like Gradle's
    /// `implementation` dependencies.
    public var dependencies: [String] = []
    /// Local `.aar`/`.jar` files packaged into the app (`--android-library`).
    public var libraries: [String] = []
    /// Repositories searched for `dependencies` (`--maven-repository`).
    /// Empty means Google's Maven repository, then Maven Central.
    public var mavenRepositories: [String] = []
    /// Internal opt-in for local Maven repository fixtures; not exposed by the CLI.
    package var allowLocalMavenRepositories: Bool = false
    /// Download cache (`--maven-cache`); defaults to `~/.kswiftk/maven`.
    public var mavenCachePath: String?
    /// Resolve only from the cache (`--offline`).
    public var offline: Bool = false
    /// Package of the app's `R` class and of relative component names,
    /// for manifests without a `package` attribute (`--android-namespace`).
    public var namespace: String?
    /// Application ID (`--android-application-id`); defaults to the namespace.
    public var applicationID: String?
    /// `targetSdkVersion` (`--android-target-sdk`).
    public var targetSdk: Int?
    /// `versionCode` / `versionName` (`--android-version-code`, `--android-version-name`).
    public var versionCode: Int?
    public var versionName: String?
    /// Mark the application debuggable (`--android-debuggable`), as AGP
    /// debug builds do.
    public var debuggable: Bool = false
    /// Java sources compiled with `javac` before the Kotlin sources, which
    /// can then call them (`.java` inputs).
    public var javaSources: [String] = []

    /// Whether any library input or Maven dependency is present.
    public var hasLibraryInputs: Bool { !dependencies.isEmpty || !libraries.isEmpty }

    public init(
        sdkPath: String? = nil,
        buildToolsVersion: String? = nil,
        compileSdk: String? = nil,
        minAPI: Int? = nil,
        manifestPath: String? = nil,
        resourcePath: String? = nil,
        assetPath: String? = nil,
        keystorePath: String? = nil,
        keyAlias: String? = nil,
        storePassword: String? = nil,
        keyPassword: String? = nil
    ) {
        self.sdkPath = sdkPath
        self.buildToolsVersion = buildToolsVersion
        self.compileSdk = compileSdk
        self.minAPI = minAPI
        self.manifestPath = manifestPath
        self.resourcePath = resourcePath
        self.assetPath = assetPath
        self.keystorePath = keystorePath
        self.keyAlias = keyAlias
        self.storePassword = storePassword
        self.keyPassword = keyPassword
    }
}

public enum NameBasedDestructuringMode: String, Equatable {
    case disabled
    case complete
}

/// How `kotlin.assert` checks are enabled, mirroring kotlinc `-Xassertions`.
/// `jvm`/`legacy` defer the decision to the process runtime state (the
/// `KK_ASSERTIONS_ENABLED` / `KOTLIN_ASSERTIONS_ENABLED` environment
/// variables, default disabled — KUU-2751). `alwaysEnable`/`alwaysDisable`
/// bake the state into the produced executable so `assert` fires (or not)
/// regardless of the environment, matching kotlinc's compile-time modes.
public enum AssertionsMode: String, Equatable, Sendable {
    case jvm
    case legacy
    case alwaysEnable = "always-enable"
    case alwaysDisable = "always-disable"

    /// The process state the executable entry wrapper forces at startup, or
    /// `nil` when the runtime environment decides (`jvm`/`legacy`).
    public var forcedState: Bool? {
        switch self {
        case .alwaysEnable: true
        case .alwaysDisable: false
        case .jvm, .legacy: nil
        }
    }
}

/// Thread-safety mode for `by lazy { }` delegates (P5-80).
public enum LazyDelegateThreadSafetyMode: Int, Equatable {
    /// `LazyThreadSafetyMode.SYNCHRONIZED` – uses a lock (default).
    case synchronized = 1
    /// `LazyThreadSafetyMode.NONE` – no synchronization.
    case none = 0
    /// `LazyThreadSafetyMode.PUBLICATION` – concurrent initializers may race, but only one result is published.
    case publication = 2
}

public enum DiagnosticsFormat: String, Equatable {
    case text
    /// JSON format conforming to the LSP diagnostic schema.
    case json
}

public struct CompilerOptions: Equatable {
    public var moduleName: String

    package static let invalidModuleNameMessage = "Module name must be nonempty and contain no path separators, '..', leading dot or control characters."

    package static func isValidModuleName(_ name: String) -> Bool {
        // Check path delimiters as UTF-8 bytes, not grapheme clusters: a
        // combining mark after a delimiter must not hide it from validation.
        let bytes = name.utf8
        return !bytes.isEmpty && bytes.first != 0x2E
            && !bytes.contains(0x2F) && !bytes.contains(0x5C)
            && !zip(bytes, bytes.dropFirst()).contains { $0.0 == 0x2E && $0.1 == 0x2E }
            && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }

    public var inputs: [String]
    public var outputPath: String
    public var emit: EmitMode
    public var searchPaths: [String]
    public var libraryPaths: [String]
    public var linkLibraries: [String]
    public var target: TargetTriple
    public var optLevel: OptimizationLevel
    public var debugInfo: Bool
    public var frontendFlags: [String]
    /// Trusted embedding host/operator opt-in; never inferred from frontend flags.
    public var allowDynamicJVMPlugins: Bool

    public var requestsDynamicJVMPlugins: Bool {
        frontendFlags.contains { $0.hasPrefix("-Xplugin=") }
    }
    public var irFlags: [String]
    public var runtimeFlags: [String]
    public var diagnosticsFormat: DiagnosticsFormat
    /// Exact file-level entry point, used by generated test executables.
    public var entryPointFQName: String?
    /// JVM classpath entries, in lookup order (JAR files or class directories).
    public var jvmClasspath: [String]
    /// Target Java release for generated JVM classfiles.
    public var jvmTarget: JVMTarget
    /// Emit MethodParameters for Java reflection.
    public var javaParameters: Bool
    /// Package the bundled Kotlin/JVM runtime in an application JAR.
    public var includeJVMRuntime: Bool
    /// Android SDK toolchain options for `dex`/`apk` emission.
    public var android: AndroidOptions

    /// `kswiftc --run`: execute the program right after compiling it, using the
    /// KIR interpreter when it covers the program (see `KIRInterpreter`).
    public var runsImmediately: Bool {
        frontendFlags.contains("run")
    }

    public static let legacyNonExhaustiveWhenFlag = "legacy-non-exhaustive-when"

    public var nameBasedDestructuringMode: NameBasedDestructuringMode {
        frontendFlags.contains("name-based-destructuring=complete")
            || frontendFlags.contains("-Xname-based-destructuring=complete")
            ? .complete
            : .disabled
    }

    /// Whether this compilation produces common-module metadata that may
    /// retain expect declarations without local actual declarations.
    public var isCommonModule: Bool {
        emit == .library || frontendFlags.contains("common-module")
    }

    public var stdlibSearchPaths: [String]
    public var includeStdlib: Bool

    /// Path to the incremental compilation cache directory, if any.
    /// Incremental compilation is enabled when either this is non-nil or the
    /// `incremental` frontend flag is set, unless `no-incremental` is set.
    /// Without an explicit path the cache
    /// lives in the compiler-managed per-user cache directory, never in the
    /// workspace. When enabled and an authenticated cache is available, exact
    /// no-op builds restore the previous output artifact.
    public var incrementalCachePath: String?

    // An internal, per-driver-run snapshot, never a user-supplied option.
    // Equatable includes the stored SHA-256 fingerprint parts, so cache hash
    // memoization cannot equate different accepted input byte sequences.
    var lombokConfigSnapshot: LombokConfigSnapshot? = nil

    /// When true, compile only the bundled/residual stdlib into a .kklib.
    public var stdlibOnly: Bool
    var skipsDeclaredBundledBodies = false
    /// Path to a prebuilt stdlib .kklib. Disables bundled source injection.
    public var stdlibLibraryPath: String?
    /// Whether the compiler may resolve the process default stdlib artifact.
    /// CLI debug runs can disable this with `--stdlib-from-source`.
    public var allowDefaultStdlibLibrary: Bool
    /// Which bundled stdlib sources are injected, and which default artifact
    /// is resolved (`--profile`, KUU-3016). An explicit `stdlibLibraryPath`
    /// must have been built for the same profile.
    public var stdlibProfile: StdlibProfile

    /// Search paths ordered with stdlibLibraryPath first and duplicates removed.
    public var effectiveLibrarySearchPaths: [String] {
        var result: [String] = []
        var seen: Set<String> = []
        let all = (stdlibLibraryPath.map { [$0] } ?? []) + searchPaths
        for path in all {
            let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    /// `-l` names that resolve to a `.kklib` bundle under the kklib search
    /// paths are consumed as Kotlin libraries: their metadata and objects
    /// already reach Sema and the linker through
    /// `effectiveLibrarySearchPaths`. Passing the same name to the native
    /// linker makes `ld` look for `lib<name>.a/.dylib`, which does not
    /// exist (KUU-4460). Only unresolved names are forwarded to `ld`.
    public var nativeLinkLibraries: [String] {
        linkLibraries.filter { !isKotlinLinkLibrary($0) }
    }

    /// Whether `-l<name>` resolves to `lib<name>.kklib` or `<name>.kklib`
    /// under the kklib search paths — either as a search path itself or a
    /// bundle inside a searched directory.
    public func isKotlinLinkLibrary(_ name: String) -> Bool {
        guard !name.isEmpty, !name.contains("/") else { return false }
        let candidates = ["lib\(name).kklib", "\(name).kklib"]
        for rawPath in effectiveLibrarySearchPaths {
            let path = URL(fileURLWithPath: rawPath).standardizedFileURL.path
            if candidates.contains((path as NSString).lastPathComponent) {
                return true
            }
            for candidate in candidates {
                var isDirectory = ObjCBool(false)
                let fullPath = path + "/" + candidate
                if FileManager.default.fileExists(atPath: fullPath, isDirectory: &isDirectory),
                   isDirectory.boolValue
                {
                    return true
                }
            }
        }
        return false
    }

    /// Optional path to a prebuilt stdlib `.kklib` used as a fallback when a
    /// compilation requests bundled stdlib. Test support sets this once per
    /// process to share a single compiled stdlib artifact across many tests.
    /// Compilations that must exercise the bundled-source injection path opt out
    /// with `allowDefaultStdlibLibrary: false`.
    nonisolated(unsafe) public static var defaultStdlibLibraryPath: String? = nil

    /// Returns whether the process default stdlib artifact applies to a run.
    /// All emit modes share the artifact-backed default. Source/introspection
    /// callers opt out with `allowDefaultStdlibLibrary: false`; building the
    /// stdlib itself must always use its sources.
    public static func shouldUseDefaultStdlib(
        allowDefaultStdlibLibrary: Bool,
        includeStdlib: Bool,
        stdlibOnly: Bool,
        stdlibLibraryPath: String?,
        emit: EmitMode
    ) -> Bool {
        !emit.isJVM && allowDefaultStdlibLibrary && includeStdlib && !stdlibOnly
            && stdlibLibraryPath == nil
    }

    public init(
        moduleName: String,
        inputs: [String],
        outputPath: String,
        emit: EmitMode,
        searchPaths: [String] = [],
        libraryPaths: [String] = [],
        linkLibraries: [String] = [],
        target: TargetTriple,
        optLevel: OptimizationLevel = .O0,
        debugInfo: Bool = false,
        frontendFlags: [String] = [],
        irFlags: [String] = [],
        runtimeFlags: [String] = [],
        stdlibSearchPaths: [String] = [],
        includeStdlib: Bool = true,
        incrementalCachePath: String? = nil,
        diagnosticsFormat: DiagnosticsFormat = .text,
        stdlibOnly: Bool = false,
        stdlibLibraryPath: String? = nil,
        allowDefaultStdlibLibrary: Bool = true,
        entryPointFQName: String? = nil,
        jvmClasspath: [String] = [],
        jvmTarget: JVMTarget = .java8,
        javaParameters: Bool = false,
        includeJVMRuntime: Bool = false,
        stdlibProfile: StdlibProfile = .full,
        android: AndroidOptions = AndroidOptions(),
        allowDynamicJVMPlugins: Bool = false
    ) {
        self.moduleName = moduleName
        self.inputs = inputs
        self.outputPath = outputPath
        self.emit = emit
        self.searchPaths = searchPaths
        self.libraryPaths = libraryPaths
        self.linkLibraries = linkLibraries
        self.target = target
        self.optLevel = optLevel
        self.debugInfo = debugInfo
        self.frontendFlags = frontendFlags
        self.allowDynamicJVMPlugins = allowDynamicJVMPlugins
        self.irFlags = irFlags
        self.runtimeFlags = runtimeFlags
        self.stdlibSearchPaths = stdlibSearchPaths
        self.allowDefaultStdlibLibrary = allowDefaultStdlibLibrary

        self.stdlibLibraryPath = stdlibLibraryPath
        self.includeStdlib = !emit.isJVM && includeStdlib && stdlibLibraryPath == nil
        self.incrementalCachePath = incrementalCachePath
        self.diagnosticsFormat = diagnosticsFormat
        self.stdlibOnly = stdlibOnly
        self.entryPointFQName = entryPointFQName
        self.jvmClasspath = jvmClasspath
        self.jvmTarget = jvmTarget
        self.javaParameters = javaParameters
        self.includeJVMRuntime = includeJVMRuntime
        self.stdlibProfile = stdlibProfile
        self.android = android

        resolveDefaultStdlib { _, _ in Self.defaultStdlibLibraryPath }
    }

    package mutating func resolveDefaultStdlib(
        using resolve: (TargetTriple, StdlibProfile) throws -> String?
    ) rethrows {
        guard Self.shouldUseDefaultStdlib(
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            includeStdlib: includeStdlib,
            stdlibOnly: stdlibOnly,
            stdlibLibraryPath: stdlibLibraryPath,
            emit: emit
        ), let path = try resolve(target, stdlibProfile) else { return }
        stdlibLibraryPath = path
        includeStdlib = false
    }

    /// Default search paths for locating Kotlin stdlib sources.
    ///
    /// Checks candidates in order and returns only paths that exist on disk:
    /// 1. `KSWIFTK_STDLIB_PATH` environment variable (if set).
    /// 2. `<prefix>/lib/kswiftk/stdlib` relative to the compiler binary (macOS).
    public static func defaultStdlibSearchPaths() -> [String] {
        let fileManager = FileManager.default
        var paths: [String] = []

        if let envPath = ProcessInfo.processInfo.environment["KSWIFTK_STDLIB_PATH"],
           !envPath.isEmpty,
           fileManager.fileExists(atPath: envPath)
        {
            paths.append(envPath)
        }

        #if os(macOS)
            if let execPath = CommandLine.arguments.first, !execPath.isEmpty {
                let execURL = URL(fileURLWithPath: execPath).resolvingSymlinksInPath()
                let prefixDir = execURL.deletingLastPathComponent().deletingLastPathComponent()
                let stdlibDir = prefixDir.appendingPathComponent("lib/kswiftk/stdlib").path
                if fileManager.fileExists(atPath: stdlibDir) {
                    paths.append(stdlibDir)
                }
            }
        #endif

        return paths
    }

    /// Marker annotations accepted by compiler-wide `-opt-in=<fqName>` flags.
    public var optInMarkerNames: [String] {
        Self.optInMarkerNames(from: frontendFlags)
    }

    public static func optInMarkerNames(from frontendFlags: [String]) -> [String] {
        var names: [String] = []
        for flag in frontendFlags {
            let trimmed = flag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                continue
            }
            let prefixes = ["opt-in=", "opt-in:"]
            guard let prefix = prefixes.first(where: { trimmed.hasPrefix($0) }) else {
                continue
            }
            let rawValue = String(trimmed.dropFirst(prefix.count))
            for name in rawValue.split(separator: ",") {
                let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !normalized.isEmpty {
                    names.append(normalized)
                }
            }
        }
        return names
    }

    private func positiveIntFlag(_ prefix: String) -> Int? {
        for flag in frontendFlags where flag.hasPrefix(prefix) {
            if let value = Int(flag.dropFirst(prefix.count)), value >= 1 {
                return value
            }
        }
        return nil
    }

    /// Default frontend worker count when `-Xfrontend jobs=N` is absent.
    /// Matches the stdlib artifact builder's default for each frontend phase.
    public static let defaultFrontendJobs = min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 8)

    /// The number of frontend parallel jobs parsed from `-Xfrontend jobs=N`.
    /// Controls Lex, Parse and BuildAST per-file concurrency and, when
    /// `semaParallelEnabled`, independent Sema preparation/body workers.
    /// Returns `defaultFrontendJobs` when no valid jobs flag is present;
    /// `jobs=1` forces sequential frontend execution.
    public var frontendJobs: Int {
        positiveIntFlag("jobs=") ?? Self.defaultFrontendJobs
    }

    /// Maximum Native function-body workers when parallel Codegen is explicitly
    /// enabled. The cap never increases the frontend worker count or enables
    /// parallel Codegen on its own. Partitioned object emission retains its
    /// separate primary-globals task; the cap is not a total-context limit.
    public var codegenWorkers: Int {
        guard frontendFlags.contains("codegen-parallel") else { return 1 }
        if let limit = positiveIntFlag("codegen-jobs=") {
            return min(frontendJobs, limit)
        }
        return frontendJobs
    }

    public static let defaultCodegenPartitionInstructions = 131_072

    public var codegenPartitionInstructions: Int {
        positiveIntFlag("codegen-partition-instructions=") ?? Self.defaultCodegenPartitionInstructions
    }

    /// Whether Sema may use independent preparation/body workers. Enabled by
    /// default when `frontendJobs > 1`; `-Xfrontend sema-serial` forces the
    /// serial path, and `-Xfrontend sema-parallel` remains accepted for
    /// compatibility.
    public var semaParallelEnabled: Bool {
        frontendJobs > 1 && !frontendFlags.contains("sema-serial")
    }

    /// Thread-safety mode for `by lazy { }` delegates, parsed from
    /// `-Xfrontend lazy-thread-safety=SYNCHRONIZED|PUBLICATION|NONE`.
    /// Defaults to `.synchronized` when the flag is absent.
    public var lazyThreadSafetyMode: LazyDelegateThreadSafetyMode {
        for flag in frontendFlags where flag.hasPrefix("lazy-thread-safety=") {
            let value = String(flag.dropFirst("lazy-thread-safety=".count))
                .uppercased()
            switch value {
            case "NONE":
                return .none
            case "SYNCHRONIZED":
                return .synchronized
            case "PUBLICATION":
                return .publication
            default:
                return .synchronized
            }
        }
        return .synchronized
    }

    /// Controls whether runtime reflection metadata includes non-public symbols.
    /// Set with `-Xruntime reflection-metadata=all`.
    /// Defaults to `false` for public-only metadata.
    public var includeNonPublicReflectionMetadata: Bool {
        runtimeFlags.contains("reflection-metadata=all")
    }

    /// `kotlin.assert` enablement for the produced executable, set with
    /// `-Xassertions=<mode>` (kotlinc spelling) or the `-ea` / `-da` aliases;
    /// normalized into `runtimeFlags` as `assertions=<mode>`. Defaults to
    /// `jvm` — assertions are decided by the process environment at startup.
    public var assertionsMode: AssertionsMode {
        for flag in runtimeFlags.reversed() {
            guard flag.hasPrefix("assertions="),
                  let mode = AssertionsMode(rawValue: String(flag.dropFirst("assertions=".count)))
            else { continue }
            return mode
        }
        return .jvm
    }

    /// Kotlin's new inference mode. Accepts either the raw compiler argument
    /// spelling (`-Xnew-inference`) or the normalized frontend flag
    /// (`new-inference`) for compatibility with direct tests and CLI parsing.
    public var useNewInference: Bool {
        frontendFlags.contains("-Xnew-inference") || frontendFlags.contains("new-inference")
    }

    /// Enables unrestricted builder inference. Accepts either the raw compiler
    /// argument spelling or the normalized frontend flag.
    public var useUnrestrictedBuilderInference: Bool {
        frontendFlags.contains("-Xunrestricted-builder-inference")
            || frontendFlags.contains("unrestricted-builder-inference")
    }

    public var useProperTypeInferenceConstraintsProcessing: Bool {
        frontendFlags.contains("ProperTypeInferenceConstraintsProcessing")
            || frontendFlags.contains("proper-type-inference-constraints-processing")
    }

    /// Enables Kotlin's experimental full value class declaration rules.
    /// Accept the compiler option spelling and the language feature name used
    /// by Kotlin's test directives so both CLI and direct frontend clients can
    /// select the same mode.
    public var fullValueClassesEnabled: Bool {
        frontendFlags.contains("full-value-classes")
            || frontendFlags.contains("-Xfull-value-classes")
            || frontendFlags.contains("FullValueClasses")
            || frontendFlags.contains("+FullValueClasses")
    }

    /// Enables implicit conversion of signed integer constants to unsigned
    /// parameter types when both sides carry `@ImplicitIntegerCoercion`.
    public var implicitSignedToUnsignedIntegerConversionEnabled: Bool {
        frontendFlags.contains("ImplicitSignedToUnsignedIntegerConversion")
            || frontendFlags.contains("+ImplicitSignedToUnsignedIntegerConversion")
    }
}

import Foundation
import SHA256Support
#if canImport(CryptoKit)
import CryptoKit
#elseif canImport(Crypto)
import Crypto
#endif
#if canImport(Darwin)
import Dispatch
#elseif canImport(Glibc)
import Glibc
#endif

package enum AndroidBuildTool {
    package static func run(
        tool: String,
        executable: String,
        arguments: [String],
        currentDirectoryPath: String? = nil,
        signingEnvironment: [String: String] = [:],
        phaseTimer: PhaseTimer?,
        subPhaseName: String
    ) throws {
        do {
            _ = try CommandRunner.run(
                executable: executable, arguments: arguments,
                currentDirectoryPath: currentDirectoryPath,
                environmentOverrides: signingEnvironment,
                phaseTimer: phaseTimer, subPhaseName: subPhaseName,
                timeout: 600
            )
        } catch let error as CommandRunnerError {
            let detail = signingEnvironment.isEmpty ? describe(error) : describeSigningFailure(error)
            throw AndroidPackagingError.commandFailed(tool: tool, detail: detail)
        } catch {
            let detail = signingEnvironment.isEmpty ? String(describing: error) : "signing command failed"
            throw AndroidPackagingError.commandFailed(tool: tool, detail: detail)
        }
    }

    private static func describeSigningFailure(_ error: CommandRunnerError) -> String {
        switch error {
        case .launchFailed: "failed to launch"
        case .timedOut: "timed out"
        case let .nonZeroExit(result): "exit \(result.exitCode)"
        }
    }

    private static func describe(_ error: CommandRunnerError) -> String {
        switch error {
        case let .launchFailed(reason):
            return "failed to launch: \(reason)"
        case let .nonZeroExit(result):
            let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            let stdout = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            var output = [stdout, stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            if output.count > 4_000 { output = String(output.prefix(4_000)) + "…" }
            return "exit \(result.exitCode)\(output.isEmpty ? "" : ": \(output)")"
        case let .timedOut(reason):
            return "timed out: \(reason)"
        }
    }

    package static func makeWorkDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-android-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

struct BuiltinTypeNames {
    let int: InternedString
    let long: InternedString
    let float: InternedString
    let double: InternedString
    let boolean: InternedString
    let char: InternedString
    let string: InternedString
    let uint: InternedString
    let ulong: InternedString
    let ubyte: InternedString
    let ushort: InternedString
    let byte: InternedString
    let short: InternedString
    let any: InternedString
    let unit: InternedString
    let nothing: InternedString
    let annotation: InternedString

    init(interner: StringInterner) {
        self = interner.cachedBuiltinTypeNames {
            Self(uncachedInterner: interner)
        }
    }

    private init(uncachedInterner interner: StringInterner) {
        self.int = interner.intern("Int")
        self.long = interner.intern("Long")
        self.float = interner.intern("Float")
        self.double = interner.intern("Double")
        self.boolean = interner.intern("Boolean")
        self.char = interner.intern("Char")
        self.string = interner.intern("String")
        self.uint = interner.intern("UInt")
        self.ulong = interner.intern("ULong")
        self.ubyte = interner.intern("UByte")
        self.ushort = interner.intern("UShort")
        self.byte = interner.intern("Byte")
        self.short = interner.intern("Short")
        self.any = interner.intern("Any")
        self.unit = interner.intern("Unit")
        self.nothing = interner.intern("Nothing")
        self.annotation = interner.intern("Annotation")
    }

    func primitiveType(for name: InternedString) -> PrimitiveType? {
        if name == int { return .int }
        if name == long { return .long }
        if name == float { return .float }
        if name == double { return .double }
        if name == boolean { return .boolean }
        if name == char { return .char }
        if name == uint { return .uint }
        if name == ulong { return .ulong }
        if name == ubyte { return .ubyte }
        if name == ushort { return .ushort }
        if name == byte { return .byte }
        if name == short { return .short }
        return nil
    }

    func resolveBuiltinType(
        _ name: InternedString,
        nullability: Nullability = .nonNull,
        types: TypeSystem
    ) -> TypeID? {
        if name == string {
            return types.withNullability(nullability, for: types.stringType)
        }
        if let prim = primitiveType(for: name) {
            return types.withNullability(nullability, for: types.make(.primitive(prim, .nonNull)))
        }
        if name == any {
            return nullability == .nullable ? types.nullableAnyType : types.anyType
        }
        if name == unit { return types.withNullability(nullability, for: types.unitType) }
        if name == nothing { return nullability == .nullable ? types.nullableNothingType : types.nothingType }
        if name == annotation {
            if let symbol = types.annotationInterfaceSymbol {
                return types.make(.classType(ClassType(classSymbol: symbol, nullability: nullability)))
            }
        }
        return nil
    }
}

func runFrontendSyntaxPhases(_ context: CompilationContext) throws {
    try LoadSourcesPhase().run(context)
    try LexPhase().run(context)
    try ParsePhase().run(context)
    try BuildASTPhase().run(context)
    context.stdlibSemaSnapshot?.restoreSyntax(in: context)
}

public enum FrontendContinuationPolicy: Sendable {
    case stopOnError

    case continueAfterParseError
}

public struct FrontendResult {
    public let context: CompilationContext
    public let diagnostics: [Diagnostic]

    public init(context: CompilationContext, diagnostics: [Diagnostic]) {
        self.context = context
        self.diagnostics = diagnostics
    }
}

public extension CompilerDriver {
    func runFrontend(
        options: CompilerOptions,
        inMemorySources: [String: Data] = [:],
        continuationPolicy: FrontendContinuationPolicy = .stopOnError
    ) -> FrontendResult {
        let context = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: KklibSemaSession.makeInterner(options: options) ?? StringInterner()
        )

        if !inMemorySources.isEmpty, !loadBundledLeanRuntime() {
            LeanParser.reportUnavailable(context.diagnostics, at: nil)
            return FrontendResult(context: context, diagnostics: context.diagnostics.diagnostics)
        }
        for (path, data) in inMemorySources {
            _ = context.sourceManager.addFile(path: path, contents: data)
        }
        _ = backendPhasesForJavaSources(options)

        let phases: [CompilerPhase] = [LoadSourcesPhase()]
            + (options.emit.isJVM ? [JVMPreparationPhase()] : []) + [
            LexPhase(),
            ParsePhase(rejectsTopLevelStatementsOutsideScripts: true),
            BuildASTPhase(),
        ] + (options.emit.isJVM ? [JVMSourceValidationPhase(), SemaPhase(), JVMFrontendPhase()] : [SemaPhase()])

        var continuedAfterParseError = false
        for phase in phases {
            do {
                try phase.run(context)
            } catch {
                if !context.diagnostics.hasError {
                    if let fallback = Self.fallbackDiagnostic(for: error) {
                        context.diagnostics.error(fallback.code, fallback.message, range: nil)
                    } else {
                        context.diagnostics.error(
                            "KSWIFTK-ICE-0001",
                            "Compiler internal error: \(error)",
                            range: nil
                        )
                    }
                }
                break
            }
            if continuationPolicy == .continueAfterParseError,
               phase is ParsePhase,
               context.diagnostics.hasError
            {
                continuedAfterParseError = true
            }

            // The LSP policy allows Parse to hand its recovered syntax tree to
            // BuildAST and Sema. Other frontend errors, and the default policy,
            // retain the fail-fast behavior. BuildAST diagnostics are the
            // exception: they are validation errors on a complete AST, so Sema
            // still runs to surface semantic diagnostics like kotlinc does.
            if context.diagnostics.hasError {
                if phase is BuildASTPhase { continue }
                if !continuedAfterParseError {
                    break
                }
            }
        }

        context.diagnostics.sortBySourceLocation()
        return FrontendResult(context: context, diagnostics: context.diagnostics.diagnostics)
    }
}



public struct FileFingerprint: Equatable, Codable {
    public let path: String

    public let contentHash: String

    public let mtimeNanos: Int64

    public init(path: String, contentHash: String, mtimeNanos: Int64) {
        self.path = path
        self.contentHash = contentHash
        self.mtimeNanos = mtimeNanos
    }

    public static func compute(for path: String) -> FileFingerprint? {
        let url = URL(fileURLWithPath: path)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return compute(for: path, contents: data)
    }

    public static func compute(for path: String, contents: Data) -> FileFingerprint {
        let hash = sha256Hex(contents)
        let mtimeNanos = fileMtimeNanos(path: path)
        return FileFingerprint(path: path, contentHash: hash, mtimeNanos: mtimeNanos)
    }

    public func contentChanged(from other: FileFingerprint) -> Bool {
        contentHash != other.contentHash
    }

    static func sha256Hex(_ data: Data) -> String {
        let bytes = sha256Bytes(data)
        let hexChars: [Character] = Array("0123456789abcdef")
        var out = String()
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(hexChars[Int(byte >> 4)])
            out.append(hexChars[Int(byte & 0x0F)])
        }
        return out
    }

    static func sha256Bytes(_ data: Data) -> [UInt8] {
#if canImport(CryptoKit) || canImport(Crypto)
        return Array(SHA256.hash(data: data))
#else
#if DEBUG
        return cSHA256(data)
#else
        return LeanParser.fileSHA256(data)
#endif
#endif
    }

    static func cSHA256(_ data: Data) -> [UInt8] {
        CSHA256Support.digest(data)
    }

    private static func fileMtimeNanos(path: String) -> Int64 {
        let url = URL(fileURLWithPath: path)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date
        else {
            return 0
        }
        return Int64(date.timeIntervalSince1970 * 1_000_000_000)
    }
}

public struct IncrementalFrontendState: Codable {
    public static let supportedVersion = 9

    public let version: Int
    public let buildConfigurationHash: String
    public let internerValues: [String]
    public let files: [ASTFile]
    public let arenaSnapshot: ASTArenaSnapshot
    public let activeDeclsByFileRawID: [Int32: [DeclID]]
    public let tokenCountsByFileRawID: [Int32: Int]
    public let declarationCount: Int
    public let tokenCount: Int

    public init(
        buildConfigurationHash: String,
        internerValues: [String],
        files: [ASTFile],
        arenaSnapshot: ASTArenaSnapshot,
        activeDeclsByFileRawID: [Int32: [DeclID]],
        tokenCountsByFileRawID: [Int32: Int],
        declarationCount: Int,
        tokenCount: Int
    ) {
        version = Self.supportedVersion
        self.buildConfigurationHash = buildConfigurationHash
        self.internerValues = internerValues
        self.files = files
        self.arenaSnapshot = arenaSnapshot
        self.activeDeclsByFileRawID = activeDeclsByFileRawID
        self.tokenCountsByFileRawID = tokenCountsByFileRawID
        self.declarationCount = declarationCount
        self.tokenCount = tokenCount
    }

    public init?(context ctx: CompilationContext, buildConfigurationHash: String) {
        guard let ast = ctx.ast else {
            return nil
        }
        var tokenCountsByFileRawID = ctx.incrementalFrontendState?.tokenCountsByFileRawID ?? [:]
        for (fileID, tokens) in ctx.tokensByFile {
            tokenCountsByFileRawID[fileID.rawValue] = tokens.count
        }
        self.init(
            buildConfigurationHash: buildConfigurationHash,
            internerValues: ctx.interner.snapshotValues(),
            files: ast.files,
            arenaSnapshot: ast.arena.snapshot(),
            activeDeclsByFileRawID: ast.activeDeclsByFileRawID,
            tokenCountsByFileRawID: tokenCountsByFileRawID,
            declarationCount: ast.declarationCount,
            tokenCount: ast.tokenCount
        )
    }
}



/// Marked `@unchecked Sendable` because the result is produced on the spawned
/// thread and consumed on the caller thread; the join back to the caller
/// thread (a semaphore wait on Darwin, `pthread_join` elsewhere) provides the
/// synchronization that makes this safe.
private final class LargeStackWorkBox: @unchecked Sendable {
    let body: () throws -> Any
    var result: Result<Any, any Error>?

    init(body: @escaping () throws -> Any) {
        self.body = body
    }

    func run() {
        result = Result(catching: body)
    }
}

#if !canImport(Darwin)
private func largeStackThreadEntry(_ arg: UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer? {
    let box = Unmanaged<LargeStackWorkBox>.fromOpaque(arg!).takeUnretainedValue()
    box.run()
    return nil
}
#endif

/// Recursive compiler phases (notably KIR expression lowering, whose frames are
/// large) can overflow small thread stacks. Swift Testing executes tests as tasks
/// on the Swift Concurrency cooperative pool, whose threads have 512 KiB stacks,
/// so lowering even moderately nested expressions there crashes with SIGBUS
/// (signal 10). Hopping to a thread with a large fixed stack makes recursion
/// headroom independent of the calling thread.
///
/// The caller blocks until the work completes, so a cooperative-pool thread is
/// occupied for exactly as long as it would have been running the work inline —
/// the hop trades no parallelism for the larger stack.
///
/// Callers must pass a `@Sendable` escaping closure. Non-`Sendable` inputs can be
/// wrapped in a private `@unchecked Sendable` work object and invoked from the
/// closure, which keeps the cross-thread capture explicit and avoids relying on
/// `withoutActuallyEscaping` for thread hops.
enum LargeStackExecutor {
    private static let stackSize = 64 << 20

    static func run<T>(
        _ body: @escaping @Sendable () throws -> T
    ) throws -> T {
        let box = LargeStackWorkBox { try body() as Any }

        #if canImport(Darwin)
        // `pthread_t` has no zero-argument initializer on current Darwin SDKs
        // (it's a bare `UnsafeMutablePointer`, unlike Glibc's integer typedef).
        // A `var thread: pthread_t?` + `pthread_create(&thread, ...)` shape
        // type-checks, but on this toolchain (Swift 6.3.3 / SDK MacOSX26.5)
        // `swift-frontend` reliably crashes (SIGABRT) in the SIL
        // `SendNonSendable` region-isolation pass when lowering that exact
        // call pattern here -- reproduced across several refactorings of the
        // surrounding code (BUG-192). `Foundation.Thread` honors `stackSize`
        // on Darwin, so it sidesteps raw pthreads entirely rather than
        // chasing `pthread_create`'s SDK-specific signature.
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.run()
            done.signal()
        }
        thread.stackSize = stackSize
        thread.start()
        done.wait()
        #else
        var attr = pthread_attr_t()
        guard pthread_attr_init(&attr) == 0 else {
            box.run()
            return try box.result!.get() as! T
        }
        defer { _ = pthread_attr_destroy(&attr) }

        _ = pthread_attr_setstacksize(&attr, stackSize)

        var thread = pthread_t()
        let boxPtr = Unmanaged.passUnretained(box).toOpaque()

        guard pthread_create(&thread, &attr, largeStackThreadEntry, boxPtr) == 0 else {
            box.run()
            return try box.result!.get() as! T
        }

        _ = pthread_join(thread, nil)
        #endif
        return try box.result!.get() as! T
    }
}

enum LeanSafeMemberExpressionPlanner {
    struct Plan {
        let usesSafeDispatch: Bool
        let restoresPrimitiveReceiver: Bool
        let allocatesResultSlot: Bool
        let materializesNull: Bool
        let materializesUnitFallback: Bool
    }

    static func authoritativePlan(
        receiverIsPrimitive: Bool,
        receiverIsBoxedPrimitive: Bool,
        resultIsVoidUnit: Bool,
        resultIsUnitReference: Bool,
        discarded: Bool,
        branchCompletesNormally: Bool
    ) -> Plan {
        let input = SafeMemberExpressionPlanInput(
            receiverIsPrimitive: receiverIsPrimitive ? 1 : 0,
            receiverIsBoxedPrimitive: receiverIsBoxedPrimitive ? 1 : 0,
            resultIsVoidUnit: resultIsVoidUnit ? 1 : 0,
            resultIsUnitReference: resultIsUnitReference ? 1 : 0,
            discarded: discarded ? 1 : 0,
            branchCompletesNormally: branchCompletesNormally ? 1 : 0
        )
        let result = requireLeanResult(LeanParser.safeMemberExpressionPlan(input))
        let flags = [
            result.usesSafeDispatch,
            result.restoresPrimitiveReceiver,
            result.allocatesResultSlot,
            result.materializesNull,
            result.materializesUnitFallback,
        ]
        guard flags.allSatisfy({ $0 <= 1 }) else {
            preconditionFailure("Lean safe member expression plan returned an invalid flag.")
        }
        return Plan(
            usesSafeDispatch: result.usesSafeDispatch != 0,
            restoresPrimitiveReceiver: result.restoresPrimitiveReceiver != 0,
            allocatesResultSlot: result.allocatesResultSlot != 0,
            materializesNull: result.materializesNull != 0,
            materializesUnitFallback: result.materializesUnitFallback != 0
        )
    }
}

/// Planner for the suppression matching decision (KUU-4878): an entry applies
/// only when its range contains the diagnostic range within the same file and
/// its severity constraint is satisfied.
public enum LeanSuppressionRangePlanner {
    public struct Entry {
        public let file: Int
        public let startOffset: Int
        public let endOffset: Int
        /// 0 = unconstrained; otherwise the severity encoding.
        public let severityConstraint: UInt64

        public init(file: Int, startOffset: Int, endOffset: Int, severityConstraint: UInt64) {
            self.file = file
            self.startOffset = startOffset
            self.endOffset = endOffset
            self.severityConstraint = severityConstraint
        }
    }

    public static func severityEncoding(_ severity: DiagnosticSeverity) -> UInt64 {
        switch severity {
        case .error: return 1
        case .warning: return 2
        case .note: return 3
        case .info: return 4
        }
    }

    public static func applies(entries: [Entry], queryFile: Int, queryStart: Int, queryEnd: Int, querySeverity: UInt64) -> Bool {
        var input: [UInt64] = [
            UInt64(entries.count),
            UInt64(bitPattern: Int64(queryFile)),
            UInt64(bitPattern: Int64(queryStart)),
            UInt64(bitPattern: Int64(queryEnd)),
            querySeverity,
        ]
        for entry in entries {
            input.append(UInt64(bitPattern: Int64(entry.file)))
            input.append(UInt64(bitPattern: Int64(entry.startOffset)))
            input.append(UInt64(bitPattern: Int64(entry.endOffset)))
            input.append(entry.severityConstraint)
        }
        guard let result = LeanParser.runScan(SuppressionRangeInput(words: input)), result.valid != 0 else {
            preconditionFailure("LeanSuppressionRangePlanner did not return a valid result")
        }
        return result.suppressed != 0
    }

}

/// `group:artifact` identity of a Maven module, independent of version.
package struct MavenModuleID: Hashable, Comparable, Sendable, CustomStringConvertible {
    package let group: String
    package let artifact: String

    package init(group: String, artifact: String) {
        self.group = group
        self.artifact = artifact
    }

    package var description: String { "\(group):\(artifact)" }

    package static func < (lhs: Self, rhs: Self) -> Bool { lhs.description < rhs.description }
}

/// `group:artifact:version` as given to `--android-dependency`.
package struct MavenCoordinate: Hashable, Sendable, CustomStringConvertible {
    package let module: MavenModuleID
    package let version: String

    package init(module: MavenModuleID, version: String) {
        self.module = module
        self.version = version
    }

    package init?(parsing text: String) {
        guard let parts = LeanParser.splitMavenCoordinate(text) else { return nil }
        let group = String(parts.group)
        let artifact = String(parts.artifact)
        let version = String(parts.version)
        // Foundation's substring search can match a slash inside a Character, depending on the host.
        guard !group.contains("/"), !artifact.contains("/"), !version.contains("/") else { return nil }
        self.init(module: MavenModuleID(group: group, artifact: artifact), version: version)
    }

    package var description: String { "\(module):\(version)" }

    /// Repository-relative directory: `androidx/core/core/1.13.1`.
    package var directory: String {
        module.group.replacingOccurrences(of: ".", with: "/") + "/\(module.artifact)/\(version)"
    }

    package func fileName(_ suffix: String) -> String { "\(module.artifact)-\(version)\(suffix)" }
}

/// Version ordering used for conflict resolution. It follows Gradle's
/// rules (the resolver Android builds use) rather than Maven's: parts split
/// at `.`, `-`, `_`, `+` and digit/letter boundaries; numeric parts compare
/// numerically and rank above words; `dev` < other words < `rc` <
/// `snapshot` < `final` < `ga` < `release` < `sp`. A trailing word makes a
/// version older (`1.0-alpha01` < `1.0`), a trailing number newer.
package enum MavenVersion {
    package static func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        LeanParser.compareMavenVersions(encode(lhs), encode(rhs))
    }

    package static func isNewer(_ lhs: String, than rhs: String) -> Bool {
        compare(lhs, rhs) == .orderedDescending
    }

    static func encode(_ version: String) -> [UInt64] {
        LeanParser.encodeMavenVersion(version)
    }
}

public protocol CompilerPhase {
    static var name: String { get }
    func run(_ ctx: CompilationContext) throws
}

package enum CompilerPipelineError: Error {
    case loadError
    case invalidInput(String)
    case outputUnavailable
}

public struct TokenID: RawInt32ID {
    public let rawValue: Int32

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct NodeID: RawInt32ID {
    public let rawValue: Int32

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct DeclID: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = DeclID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }
}

public struct FileID: RawInt32ID {
    public let rawValue: Int32

    public static let invalid = FileID(rawValue: -1)

    public init(rawValue: Int32 = -1) {
        self.rawValue = rawValue
    }

    public init(rawValue: Int) {
        self.rawValue = Int32(rawValue)
    }
}

public struct SourceLocation: Hashable, Sendable, Codable {
    public let file: FileID
    public let offset: Int

    public init(file: FileID, offset: Int) {
        self.file = file
        self.offset = offset
    }
}

public struct SourceRange: Hashable, Sendable, Codable {
    public let start: SourceLocation
    public let end: SourceLocation

    public init(start: SourceLocation, end: SourceLocation) {
        self.start = start
        self.end = end
    }

    public func contains(_ other: SourceRange) -> Bool {
        guard start.file == other.start.file else { return false }
        return start.offset <= other.start.offset && other.end.offset <= end.offset
    }
}

public struct LineColumn: Equatable, Sendable {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }
}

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

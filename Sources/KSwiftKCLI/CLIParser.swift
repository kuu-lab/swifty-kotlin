import CompilerCore
import Foundation

enum CLIParseError: Error, Equatable {
    case usageRequested
    case missingValue(String)
    case unsupportedEmitMode(String)
    case unsupportedOptimizationLevel(String)
    case invalidTargetTriple(String)
    case unsupportedDiagnosticsFormat(String)
    case unsupportedNameBasedDestructuringMode(String)
    case unsupportedAssertionsMode(String)
    case unknownOption(String)
    case noInputFiles
    case incompatibleStdlibOptions(String)
    case incompatibleJVMTargetOptions(String)
    case unsupportedJVMTarget(String)
    case javaParametersRequireClassOrJar
    case stdlibOnlyRequiresLibraryEmit
    case unsupportedStdlibProfile(String)
    case runRequiresExecutableEmit
    case androidOptionsRequireDEXOrAPK(String)
    case androidPackagingRequiresAPK(String)
}

enum CLIParser {
    static let usageText = """
    Usage: kswiftc [options] <input files>
      -o <path>              Output path
      --emit <mode>          executable|object|llvm|kir|library|class|jar|dex|apk
                             class: JVM output directory; jar: JVM archive (library or executable)
                             dex: Android DEX archive via d8; apk: signed Android APK
      -O0|-O1|-O2|-O3        Optimization level
      -m <name>              Module name
      --entry-point <fqname> Select the file-level executable entry function
      -I <path>              Search path
      -L <path>              Library path
      -l <name>              Link library
      --target <triple>      Target triple (arch-vendor-os[-version])
      --classpath <paths>    JVM JAR/class directories, separated by ':' (also -cp)
      -jvm-target <version>  JVM bytecode target (1.8, 9–26; default 1.8)
      -java-parameters       Emit parameter names for Java reflection (class or jar)
      -include-runtime       Package the bundled Kotlin/JVM runtime with --emit jar, dex or apk
      --android-sdk <path>   Android SDK root (default: ANDROID_HOME, ANDROID_SDK_ROOT,
                             or the platform install location)
      --android-build-tools <version>
                             Android build-tools version (default: newest installed)
      --android-compile-sdk <api>
                             Android platform for android.jar (default: newest installed)
      --android-min-api <n>  Minimum Android API level for d8/aapt2
      --manifest <path>      AndroidManifest.xml for --emit apk (default: searched in
                             ./AndroidManifest.xml, app/src/main, src/main)
      --android-res <dir>    Android resource directory compiled by aapt2 (apk only)
      --android-assets <dir> Android assets directory packaged into the APK (apk only)
      --android-keystore <path>
                             Signing keystore (default: ~/.android/debug.keystore,
                             generated via keytool when missing)
      --android-key-alias <name>
                             Key alias (default: androiddebugkey)
      --android-store-pass env:<name>  Keystore password environment variable (default: android)
      --android-key-pass env:<name>    Key password environment variable (default: store password)
      --android-dependency <group:artifact:version>
                             Maven dependency packaged with its runtime closure (dex/apk,
                             repeatable). Resolved from Google Maven and Maven Central
      --android-library <path>
                             Local .aar or .jar packaged into the app (dex/apk, repeatable)
      --maven-repository <url>
                             Repository for --android-dependency, replacing the defaults
                             (repeatable; file:// URLs allowed)
      --maven-cache <dir>    Download cache (default: ~/.kswiftk/maven or KSWIFTK_MAVEN_CACHE)
      --offline              Resolve --android-dependency from the cache only
      --android-namespace <package>
                             R class package for a manifest without a package attribute
      --android-application-id <id>
                             Application ID (default: the manifest package / namespace)
      --android-target-sdk <api>, --android-version-code <n>, --android-version-name <name>
                             Manifest uses-sdk and version values (apk only)
      --android-debuggable   Mark the application debuggable (apk only)
      <file>.java            Java sources compiled by javac before the Kotlin sources
                             (dex/apk; Java code cannot reference the Kotlin sources)
      -Xlegacy-non-exhaustive-when
                             Allow Kotlin 1.2-style non-exhaustive when statements
      -Xfrontend <flag>      Frontend feature flag (e.g. time-phases, incremental-stats,
                             common-module)
      -Xplugin=<path>        Load external compiler plugin JAR (comma-separated paths allowed)
      -P <arg>               Compiler plugin option (plugin:<id>:<key>=<value>,
                             e.g. -P plugin:org.jetbrains.kotlin.allopen:annotation=com.example.Entity)
      --incremental         Enable incremental compilation (default: on for native
                             compilation that uses a stdlib artifact)
      --incremental-cache <path>
                             Enable incremental compilation using a private cache directory
      --no-incremental      Disable incremental compilation; overrides enable flags and cache path
      -opt-in=<fqname>       Opt in to an experimental API marker
      -Xnew-inference        Enable the new type inference pipeline
      -Xunrestricted-builder-inference
                             Enable unrestricted builder inference
      -Xproper-type-inference-constraints-processing
                             Enable proper type inference constraints processing
      -Xfull-value-classes  Enable experimental full value classes
      -Xname-based-destructuring=complete
                             Enable name-based short-form destructuring in for loops
      -Xir <flag>            IR/lowering feature flag (e.g. trace-lowering)
      -Xassertions=<mode>    kotlin.assert enablement baked into the executable:
                             always-enable|always-disable|jvm|legacy
                             (jvm/legacy default: KK_ASSERTIONS_ENABLED env decides)
      -ea, -enable-assertions
                             Shorthand for -Xassertions=always-enable
      -da, -disable-assertions
                             Shorthand for -Xassertions=always-disable
      -Xruntime <flag>       Runtime feature flag
      -Xdiagnostics <format> Diagnostic output format (text|json)
      --stdlib               Include stdlib search paths (default)
      --no-stdlib            Disable automatic stdlib inclusion
      --stdlib-only          Compile bundled stdlib (.kklib by default; --emit jar for JVM)
      --cached-stdlib-path   Resolve the validated host stdlib cache and print its path
      --stdlib-library <path> Use <path>.kklib as the stdlib instead of source injection
      --stdlib-from-source   Debug fallback: inject bundled stdlib Kotlin sources
      --profile <name>       Stdlib profile: full (default) | minimal
                             minimal: default-import packages only; importing an excluded
                             package (kotlinx.coroutines, kotlin.test, kotlin.uuid, ...) is an error
      --run                  Compile and run immediately. Pure-logic programs are executed by the
                             in-process KIR interpreter (no codegen/link); anything it does not
                             model falls back to native compilation + execution
      --test                 Generate an executable runner for kotlin.test annotations
      -g                     Emit debug info
      --daemon               Run a persistent local compile daemon
      --watch                Recompile input files when they change
      --batch <manifest>     Compile many cases in one process (see BatchMode.swift)
    """

    static func parse(
        args: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> CompilerOptions {
        var inputPaths: [String] = []
        var outputPath = "./a.out"
        var explicitOutputPath = false
        var moduleName = "Main"
        var entryPointFQName: String?
        var emitMode: EmitMode = .executable
        var explicitEmitMode: EmitMode?
        var searchPaths: [String] = []
        var libraryPaths: [String] = []
        var linkLibraries: [String] = []
        var optLevel: OptimizationLevel = .O0
        var debugInfo = false
        var frontendFlags: [String] = []
        var incrementalCachePath: String?
        var irFlags: [String] = []
        var runtimeFlags: [String] = []
        var diagnosticsFormat: DiagnosticsFormat = .text
        var includeStdlib: Bool = true
        var stdlibOnly: Bool = false
        var stdlibLibraryPath: String? = nil
        var allowDefaultStdlibLibrary = true
        var stdlibProfile: StdlibProfile = .full
        var explicitIncludeStdlib: Bool? = nil
        var target = TargetTriple.hostDefault()
        var jvmClasspath: [String] = []
        var jvmTarget = JVMTarget.java8
        var explicitJVMTarget = false
        var javaParameters = false
        var includeJVMRuntime = false
        var android = AndroidOptions()
        var explicitAndroidOptions: Set<String> = []
        var runImmediately = false

        if args.isEmpty {
            throw CLIParseError.noInputFiles
        }

        var index = 0
        while index < args.count {
            let arg = args[index]

            switch arg {
            case "-h", "--help":
                throw CLIParseError.usageRequested
            case "-o":
                outputPath = try requireValue(option: arg, args: args, index: &index)
                explicitOutputPath = true
            case "-m":
                moduleName = try requireValue(option: arg, args: args, index: &index)
            case "--entry-point":
                entryPointFQName = try requireValue(option: arg, args: args, index: &index)
            case "--classpath", "-classpath", "-cp":
                let paths = try requireValue(option: arg, args: args, index: &index)
                guard !paths.isEmpty, !paths.hasPrefix("-") else { throw CLIParseError.missingValue(arg) }
                jvmClasspath += paths.split(separator: ":", omittingEmptySubsequences: false).map { $0.isEmpty ? "." : String($0) }
            case "--android-sdk", "--android-build-tools",
                 "--android-compile-sdk", "--android-min-api", "--manifest",
                 "--android-res", "--android-assets", "--android-keystore",
                 "--android-key-alias", "--android-store-pass", "--android-key-pass":
                let value = try requireValue(option: arg, args: args, index: &index)
                switch arg {
                case "--android-sdk": android.sdkPath = value
                case "--android-build-tools": android.buildToolsVersion = value
                case "--android-compile-sdk": android.compileSdk = value
                case "--android-min-api":
                    guard let api = Int(value), api > 0 else {
                        throw CLIParseError.missingValue("\(arg) requires a positive API level")
                    }
                    android.minAPI = api
                case "--manifest": android.manifestPath = value
                case "--android-res": android.resourcePath = value
                case "--android-assets": android.assetPath = value
                case "--android-keystore": android.keystorePath = value
                case "--android-key-alias": android.keyAlias = value
                case "--android-store-pass":
                    android.storePassword = try signingPassword(value, option: arg, environment: environment)
                case "--android-key-pass":
                    android.keyPassword = try signingPassword(value, option: arg, environment: environment)
                default: break
                }
                explicitAndroidOptions.insert(arg)
            case "--android-dependency", "--android-library", "--maven-repository", "--maven-cache",
                 "--android-namespace", "--android-application-id", "--android-target-sdk",
                 "--android-version-code", "--android-version-name":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard !value.isEmpty, !value.hasPrefix("-") else { throw CLIParseError.missingValue(arg) }
                switch arg {
                case "--android-dependency":
                    guard MavenCoordinate(parsing: value) != nil else {
                        throw CLIParseError.missingValue("\(arg) requires group:artifact:version")
                    }
                    android.dependencies.append(value)
                case "--android-library": android.libraries.append(value)
                case "--maven-repository": android.mavenRepositories.append(value)
                case "--maven-cache": android.mavenCachePath = value
                case "--android-namespace": android.namespace = value
                case "--android-application-id": android.applicationID = value
                case "--android-version-name": android.versionName = value
                default:
                    guard let number = Int(value), number > 0 else {
                        throw CLIParseError.missingValue("\(arg) requires a positive integer")
                    }
                    if arg == "--android-target-sdk" { android.targetSdk = number } else { android.versionCode = number }
                }
                explicitAndroidOptions.insert(arg)
            case "--offline":
                android.offline = true
                explicitAndroidOptions.insert(arg)
            case "--android-debuggable":
                android.debuggable = true
                explicitAndroidOptions.insert(arg)
            case _ where arg.hasPrefix("--android-sdk="):
                android.sdkPath = String(arg.dropFirst("--android-sdk=".count)); explicitAndroidOptions.insert("--android-sdk")
            case _ where arg.hasPrefix("--android-build-tools="):
                android.buildToolsVersion = String(arg.dropFirst("--android-build-tools=".count)); explicitAndroidOptions.insert("--android-build-tools")
            case _ where arg.hasPrefix("--android-compile-sdk="):
                android.compileSdk = String(arg.dropFirst("--android-compile-sdk=".count)); explicitAndroidOptions.insert("--android-compile-sdk")
            case _ where arg.hasPrefix("--android-min-api="):
                let value = String(arg.dropFirst("--android-min-api=".count))
                guard let api = Int(value), api > 0 else {
                    throw CLIParseError.missingValue("--android-min-api requires a positive API level")
                }
                android.minAPI = api; explicitAndroidOptions.insert("--android-min-api")
            case _ where arg.hasPrefix("--manifest="):
                android.manifestPath = String(arg.dropFirst("--manifest=".count)); explicitAndroidOptions.insert("--manifest")
            case _ where arg.hasPrefix("--android-res="):
                android.resourcePath = String(arg.dropFirst("--android-res=".count)); explicitAndroidOptions.insert("--android-res")
            case _ where arg.hasPrefix("--android-assets="):
                android.assetPath = String(arg.dropFirst("--android-assets=".count)); explicitAndroidOptions.insert("--android-assets")
            case _ where arg.hasPrefix("--android-keystore="):
                android.keystorePath = String(arg.dropFirst("--android-keystore=".count)); explicitAndroidOptions.insert("--android-keystore")
            case _ where arg.hasPrefix("--android-key-alias="):
                android.keyAlias = String(arg.dropFirst("--android-key-alias=".count)); explicitAndroidOptions.insert("--android-key-alias")
            case _ where arg.hasPrefix("--android-store-pass="):
                let option = "--android-store-pass"
                android.storePassword = try signingPassword(
                    String(arg.dropFirst(option.count + 1)), option: option, environment: environment
                )
                explicitAndroidOptions.insert(option)
            case _ where arg.hasPrefix("--android-key-pass="):
                let option = "--android-key-pass"
                android.keyPassword = try signingPassword(
                    String(arg.dropFirst(option.count + 1)), option: option, environment: environment
                )
                explicitAndroidOptions.insert(option)
            case "-jvm-target":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard !value.hasPrefix("-") else { throw CLIParseError.missingValue(arg) }
                guard let parsed = JVMTarget(rawValue: value) else {
                    throw CLIParseError.unsupportedJVMTarget(value)
                }
                jvmTarget = parsed
                explicitJVMTarget = true
            case _ where arg.hasPrefix("-jvm-target="):
                let value = String(arg.dropFirst("-jvm-target=".count))
                guard let parsed = JVMTarget(rawValue: value) else {
                    throw CLIParseError.unsupportedJVMTarget(value)
                }
                jvmTarget = parsed
                explicitJVMTarget = true
            case "-java-parameters":
                javaParameters = true
            case "-include-runtime":
                includeJVMRuntime = true
            case "--emit":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard let mode = parseEmitMode(value) else {
                    throw CLIParseError.unsupportedEmitMode(value)
                }
                emitMode = mode
                explicitEmitMode = mode
            case _ where arg.hasPrefix("-O"):
                guard let level = parseOptimizationLevel(String(arg.dropFirst())) else {
                    throw CLIParseError.unsupportedOptimizationLevel(arg)
                }
                optLevel = level
            case "--target":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard let parsed = parseTargetTriple(value) else {
                    throw CLIParseError.invalidTargetTriple(value)
                }
                target = parsed
            case "-opt-in", "-Xopt-in":
                let value = try requireValue(option: arg, args: args, index: &index)
                frontendFlags.append("opt-in=\(value)")
            case _ where arg.hasPrefix("-opt-in="):
                frontendFlags.append("opt-in=\(String(arg.dropFirst("-opt-in=".count)))")
            case _ where arg.hasPrefix("-Xopt-in="):
                frontendFlags.append("opt-in=\(String(arg.dropFirst("-Xopt-in=".count)))")
            case "-Xlegacy-non-exhaustive-when":
                frontendFlags.append(CompilerOptions.legacyNonExhaustiveWhenFlag)
            case "-Xfrontend":
                try frontendFlags.append(requireValue(option: arg, args: args, index: &index))
            case "-Xplugin":
                let value = try requireValue(option: arg, args: args, index: &index)
                for path in value.split(separator: ",").map(String.init) where !path.isEmpty {
                    frontendFlags.append("-Xplugin=\(path)")
                }
            case _ where arg.hasPrefix("-Xplugin="):
                let value = String(arg.dropFirst("-Xplugin=".count))
                let paths = value.split(separator: ",").map(String.init).filter { !$0.isEmpty }
                guard !paths.isEmpty else {
                    throw CLIParseError.missingValue("-Xplugin=")
                }
                for path in paths {
                    frontendFlags.append("-Xplugin=\(path)")
                }
            case "-P":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard value.hasPrefix("plugin:") else {
                    throw CLIParseError.unknownOption("-P requires plugin:<id>:<key>=<value>")
                }
                frontendFlags.append(value)
            case _ where arg.hasPrefix("-Pplugin:"):
                frontendFlags.append(String(arg.dropFirst(2)))
            case "--incremental":
                frontendFlags.append("incremental")
            case "--incremental-cache":
                let path = try requireValue(option: arg, args: args, index: &index)
                guard !path.isEmpty, !path.hasPrefix("-") else {
                    throw CLIParseError.missingValue(arg)
                }
                incrementalCachePath = path
            case "--no-incremental":
                frontendFlags.append("no-incremental")
            case "-Xnew-inference":
                frontendFlags.append("new-inference")
            case "-Xunrestricted-builder-inference":
                frontendFlags.append("unrestricted-builder-inference")
            case "-Xproper-type-inference-constraints-processing":
                frontendFlags.append("ProperTypeInferenceConstraintsProcessing")
            case "-Xfull-value-classes", "-XXLanguage:+FullValueClasses":
                frontendFlags.append("full-value-classes")
            case _ where arg.hasPrefix("-Xname-based-destructuring="):
                let mode = String(arg.dropFirst("-Xname-based-destructuring=".count))
                guard mode == "complete" else {
                    throw CLIParseError.unsupportedNameBasedDestructuringMode(mode)
                }
                frontendFlags.append("name-based-destructuring=complete")
            case _ where arg.hasPrefix("-Xassertions="):
                let mode = String(arg.dropFirst("-Xassertions=".count))
                guard AssertionsMode(rawValue: mode) != nil else {
                    throw CLIParseError.unsupportedAssertionsMode(mode)
                }
                runtimeFlags.append("assertions=\(mode)")
            case "-ea", "-enable-assertions":
                runtimeFlags.append("assertions=always-enable")
            case "-da", "-disable-assertions":
                runtimeFlags.append("assertions=always-disable")
            case "-Xir":
                try irFlags.append(requireValue(option: arg, args: args, index: &index))
            case "-Xruntime":
                try runtimeFlags.append(requireValue(option: arg, args: args, index: &index))
            case "-Xdiagnostics":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard let fmt = DiagnosticsFormat(rawValue: value) else {
                    throw CLIParseError.unsupportedDiagnosticsFormat(value)
                }
                diagnosticsFormat = fmt
            case "-I":
                try searchPaths.append(requireValue(option: arg, args: args, index: &index))
            case "-L":
                try libraryPaths.append(requireValue(option: arg, args: args, index: &index))
            case "-l":
                try linkLibraries.append(requireValue(option: arg, args: args, index: &index))
            case "--stdlib":
                includeStdlib = true
                explicitIncludeStdlib = true
            case "--no-stdlib":
                includeStdlib = false
                explicitIncludeStdlib = false
            case "--stdlib-only":
                stdlibOnly = true
                includeStdlib = true
            case "--stdlib-library":
                let path = try requireValue(option: arg, args: args, index: &index)
                stdlibLibraryPath = path
                includeStdlib = false
            case "--profile":
                let value = try requireValue(option: arg, args: args, index: &index)
                guard let profile = StdlibProfile(rawValue: value) else {
                    throw CLIParseError.unsupportedStdlibProfile(value)
                }
                stdlibProfile = profile
            case "--stdlib-from-source":
                allowDefaultStdlibLibrary = false
                includeStdlib = true
                explicitIncludeStdlib = true
            case "-g":
                debugInfo = true
            case "--run":
                runImmediately = true
            case "--test", "-generate-test-runner":
                frontendFlags.append("generate-test-runner")
            default:
                if arg.hasPrefix("-") {
                    throw CLIParseError.unknownOption(arg)
                }
                if arg.hasSuffix(".java") {
                    android.javaSources.append(arg)
                    explicitAndroidOptions.insert(".java input")
                } else {
                    inputPaths.append(arg)
                }
            }

            index += 1
        }

        if stdlibOnly {
            if !inputPaths.isEmpty {
                throw CLIParseError.incompatibleStdlibOptions("--stdlib-only cannot be combined with input files")
            }
            if stdlibLibraryPath != nil {
                throw CLIParseError.incompatibleStdlibOptions("--stdlib-only cannot be combined with --stdlib-library")
            }
            if let explicitEmitMode, explicitEmitMode != .library, !explicitEmitMode.isJVM {
                throw CLIParseError.stdlibOnlyRequiresLibraryEmit
            }
            emitMode = explicitEmitMode ?? .library
            if moduleName == "Main" {
                moduleName = "KSwiftKStdlib"
            }
            // stdlib-only is defined as the bundled/residual stdlib build;
            // keep a trailing --no-stdlib from silently producing an empty
            // artifact.
            includeStdlib = true
        }

        if stdlibLibraryPath != nil && !allowDefaultStdlibLibrary {
            throw CLIParseError.incompatibleStdlibOptions(
                "--stdlib-library cannot be combined with --stdlib-from-source"
            )
        }
        if stdlibLibraryPath != nil && explicitIncludeStdlib == true {
            throw CLIParseError.incompatibleStdlibOptions("--stdlib-library cannot be combined with --stdlib")
        }

        if stdlibProfile != .full, emitMode.isJVM {
            throw CLIParseError.incompatibleStdlibOptions(
                "--profile \(stdlibProfile.rawValue) is not supported with --emit class, jar, dex or apk"
            )
        }

        if inputPaths.isEmpty && !stdlibOnly {
            throw CLIParseError.noInputFiles
        }

        if runImmediately {
            guard explicitEmitMode == nil || explicitEmitMode == .executable else {
                throw CLIParseError.runRequiresExecutableEmit
            }
            emitMode = .executable
            frontendFlags.append("run")
            if !explicitOutputPath {
                outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent("kswiftc-run-\(UUID().uuidString)").path
                frontendFlags.append("run-temp-output")
            }
        }
        if emitMode.isJVM, !explicitOutputPath {
            switch emitMode {
            case .jvmClass: outputPath = "./classes"
            case .dex: outputPath = "./classes.dex.jar"
            case .apk: outputPath = "./app.apk"
            default: outputPath = stdlibOnly ? "./kswiftk-stdlib.jar" : "./main.jar"
            }
        }
        if !emitMode.isJVM, !jvmClasspath.isEmpty {
            throw CLIParseError.incompatibleStdlibOptions("--classpath requires --emit class, jar, dex or apk")
        }
        if explicitJVMTarget, !emitMode.isJVM {
            throw CLIParseError.incompatibleJVMTargetOptions("-jvm-target requires --emit class, jar, dex or apk")
        }
        if javaParameters, emitMode != .jvmClass, emitMode != .jvmJar {
            throw CLIParseError.javaParametersRequireClassOrJar
        }
        let isAndroidEmit = emitMode == .dex || emitMode == .apk
        if includeJVMRuntime, emitMode != .jvmJar, !isAndroidEmit {
            throw CLIParseError.incompatibleStdlibOptions("-include-runtime requires --emit jar, dex or apk")
        }
        if emitMode != .apk {
            let apkOnly = explicitAndroidOptions.filter {
                ["--manifest", "--android-res", "--android-assets",
                 "--android-keystore", "--android-key-alias",
                 "--android-store-pass", "--android-key-pass",
                 "--android-namespace", "--android-application-id", "--android-target-sdk",
                 "--android-version-code", "--android-version-name", "--android-debuggable"].contains($0)
            }
            if let flag = apkOnly.sorted().first {
                throw CLIParseError.androidPackagingRequiresAPK("\(flag) requires --emit apk")
            }
        }
        if !isAndroidEmit, !explicitAndroidOptions.isEmpty {
            let flag = explicitAndroidOptions.sorted().first ?? "--android-*"
            throw CLIParseError.androidOptionsRequireDEXOrAPK("\(flag) requires --emit dex or apk")
        }

        return CompilerOptions(
            moduleName: moduleName,
            inputs: inputPaths,
            outputPath: outputPath,
            emit: emitMode,
            searchPaths: searchPaths,
            libraryPaths: libraryPaths,
            linkLibraries: linkLibraries,
            target: target,
            optLevel: optLevel,
            debugInfo: debugInfo,
            frontendFlags: frontendFlags,
            irFlags: irFlags,
            runtimeFlags: runtimeFlags,
            stdlibSearchPaths: CompilerOptions.defaultStdlibSearchPaths(),
            includeStdlib: includeStdlib,
            incrementalCachePath: incrementalCachePath,
            diagnosticsFormat: diagnosticsFormat,
            stdlibOnly: stdlibOnly,
            stdlibLibraryPath: stdlibLibraryPath,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            entryPointFQName: entryPointFQName,
            jvmClasspath: jvmClasspath,
            jvmTarget: jvmTarget,
            javaParameters: javaParameters,
            includeJVMRuntime: includeJVMRuntime,
            stdlibProfile: stdlibProfile,
            android: android
        )
    }

    static func requestsAndroidSigningPassword(_ args: [String]) -> Bool {
        let options = ["--android-store-pass", "--android-key-pass"]
        return args.contains { argument in options.contains { argument == $0 || argument.hasPrefix($0 + "=") } }
    }

    private static func signingPassword(_ reference: String, option: String, environment: [String: String]) throws -> String {
        guard reference.hasPrefix("env:"), reference.count > 4,
              let password = environment[String(reference.dropFirst(4))]
        else {
            throw CLIParseError.missingValue("\(option) requires env:<name> for a set environment variable")
        }
        return password
    }

    private static func requireValue(option: String, args: [String], index: inout Int) throws -> String {
        index += 1
        guard index < args.count else {
            throw CLIParseError.missingValue(option)
        }
        return args[index]
    }

    private static func parseEmitMode(_ value: String) -> EmitMode? {
        switch value {
        case "executable":
            .executable
        case "object":
            .object
        case "llvm", "llvm-ir", "ll":
            .llvmIR
        case "kir", "kir-dump":
            .kirDump
        case "library", "lib":
            .library
        case "class":
            .jvmClass
        case "jar":
            .jvmJar
        case "dex":
            .dex
        case "apk":
            .apk
        default:
            nil
        }
    }

    private static func parseOptimizationLevel(_ value: String) -> OptimizationLevel? {
        switch value {
        case "O0":
            .O0
        case "O1":
            .O1
        case "O2":
            .O2
        case "O3":
            .O3
        default:
            nil
        }
    }

    private static func parseTargetTriple(_ value: String) -> TargetTriple? {
        switch value {
        case "wasm32-wasi", "wasm-wasi", "wasm32-unknown-wasi",
             "wasm32-wasip1", "wasm32-unknown-wasip1":
            return .wasmWASI
        case "wasm-js", "wasm32-js", "wasm32-unknown-js", "wasm32-web":
            return .wasmJS
        default:
            break
        }
        let parts = value.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else {
            return nil
        }
        let arch = parts[0]
        let vendor = parts[1]
        let os = parts[2]
        let version = parts.count > 3 ? parts[3] : nil
        return TargetTriple(arch: arch, vendor: vendor, os: os, osVersion: version)
    }
}

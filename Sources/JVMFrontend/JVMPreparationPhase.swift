import Foundation
import CompilerCore

/// Only JVM-specific support declarations are injected. Native stdlib bodies
/// and Native KIR/ABI lowerings never participate in this route.
package final class JVMPreparationPhase: CompilerPhase {
    package static let name = "JVMPreparation"
    static let consolePath = "<kswiftk-jvm>/console.kt"

    package let archiveCache: JVMClasspathArchiveCache?
    private let runtimeJarProvider: (any JVMRuntimeJarProviding)?

    package init(archiveCache: JVMClasspathArchiveCache? = nil, runtimeJarProvider: (any JVMRuntimeJarProviding)? = nil) {
        self.archiveCache = archiveCache
        self.runtimeJarProvider = runtimeJarProvider
    }

    package func run(_ ctx: CompilationContext) throws {
        let o = ctx.options
        let hasUnsupportedRuntimeFlags = o.runtimeFlags.contains { flag in
            guard flag.hasPrefix("assertions=") else { return true }
            return AssertionsMode(rawValue: String(flag.dropFirst("assertions=".count))) == nil
        }
        let supportsOptimization = o.optLevel == .O0 ||
            (o.optLevel == .O2 && !o.stdlibOnly && (o.emit == .jvmClass || o.emit == .jvmJar))
        guard (!o.inputs.isEmpty || o.stdlibOnly), o.stdlibLibraryPath == nil,
              o.searchPaths.isEmpty, o.libraryPaths.isEmpty, o.linkLibraries.isEmpty,
              o.entryPointFQName == nil, o.incrementalCachePath == nil,
              o.frontendFlags.allSatisfy({
                  $0 == "time-phases" || $0 == "no-incremental" || $0 == "full-value-classes"
                      || $0 == "sema-parallel" || $0 == "sema-serial"
                      || $0.hasPrefix("jobs=")
                      || $0 == CompilerOptions.legacyNonExhaustiveWhenFlag
              }),
              o.irFlags.isEmpty, !hasUnsupportedRuntimeFlags, supportsOptimization,
              !o.debugInfo, o.target == .hostDefault(),
              !ctx.sourceManager.containsFile(path: Self.consolePath) else {
            ctx.diagnostics.error("KSWIFTK-JVM-0001", "JVM requires source files and does not support Native libraries/target triples, custom entry points, incremental compilation, unsupported optimization levels, debug info or unsupported feature flags.", range: nil)
            return
        }
        let imports: JVMPreparedClasspath
        do {
            var classpath = o.jvmClasspath
            var lazyPaths: Set<String> = []
            if !o.stdlibOnly && (o.emit == .jvmClass || o.emit == .jvmJar) {
                lazyPaths.formUnion(o.jvmClasspath.map {
                    URL(fileURLWithPath: $0).standardizedFileURL.path
                })
            }
            let catalog = try JVMPreparationClasspathPlan(in: ctx)
            let libraries = o.emit == .dex || o.emit == .apk
                ? try AndroidBuildInputs.resolveLibraries(o.android)
                : nil
            if o.emit == .apk, o.android.resourcePath != nil || libraries != nil {
                let toolchain = try AndroidSDKLocator.locate(
                    sdkPath: o.android.sdkPath, buildToolsVersion: o.android.buildToolsVersion,
                    compileSdk: o.android.compileSdk
                )
                let resources = try AndroidResourceLink.prepare(
                    options: o.android, toolchain: toolchain, libraries: libraries, phaseTimer: ctx.phaseTimer
                )
                ctx.androidPreparation = AndroidPreparationAttachment(resources: resources)
            }
            if o.emit == .dex || o.emit == .apk {
                // The Android framework resolves like any other classpath
                // dependency so `android.*` types are visible to Sema. The
                // same jar later serves as the d8 --lib bootclasspath. Its
                // classes are injected lazily: only the subset reachable
                // from user sources gets a Kotlin stub, since eagerly
                // importing thousands of framework classes exhausts the
                // symbol table.
                let androidJar = try ctx.androidPreparation?.resources?.androidJarPath ?? AndroidSDKLocator.androidJarPath(
                    sdkPath: o.android.sdkPath,
                    compileSdk: o.android.compileSdk
                )
                let standardized = URL(fileURLWithPath: androidJar).standardizedFileURL.path
                lazyPaths.insert(standardized)
                if !classpath.contains(where: {
                    URL(fileURLWithPath: $0).standardizedFileURL.path == standardized
                }) {
                    classpath.append(androidJar)
                }
                // Library and Java-source jars resolve lazily as well: an app's
                // runtime closure (Compose is ~100 jars) is far larger than
                // what its sources reference.
                let inputs = try AndroidBuildInputs.prepare(
                    runtimeJarProvider: runtimeJarProvider,
                    options: o, androidJarPath: androidJar, libraries: libraries,
                    resourceClassFiles: ctx.androidPreparation?.javaResourceClassFiles ?? [],
                    phaseTimer: ctx.phaseTimer
                )
                ctx.androidPreparation = AndroidPreparationAttachment(
                    resources: ctx.androidPreparation?.resources, inputs: inputs
                )
                for jar in inputs.dexJars {
                    lazyPaths.insert(URL(fileURLWithPath: jar).standardizedFileURL.path)
                    classpath.append(jar)
                }
            }
            imports = try catalog.loadAndAttach(
                classpath, lazilyInjecting: lazyPaths, archiveCache: archiveCache, in: ctx
            )
        } catch let error as AndroidSDKError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0001", error.description, range: nil)
            return
        } catch let error as AndroidPackagingError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0002", error.description, range: nil)
            return
        } catch let error as MavenResolutionError {
            ctx.diagnostics.error("KSWIFTK-ANDROID-0003", "Cannot resolve Android dependencies: \(error.description)", range: nil)
            return
        } catch {
            ctx.diagnostics.error("KSWIFTK-JVM-0003", "Cannot read JVM classpath: \(error)", range: nil)
            return
        }
        try imports.inject(into: ctx)
    }

    package func injectJVMStdlibSources(_ ctx: CompilationContext) throws {
        try JVMPreparationClasspathPlan.injectStdlibSources(ctx)
    }
}

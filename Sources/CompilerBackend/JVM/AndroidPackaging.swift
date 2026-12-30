import Foundation

import CompilerCore

enum AndroidPackaging {
    static func emitDex(
        options: CompilerOptions,
        className: String,
        classFile: Data,
        hasMain: Bool,
        module: (String, Data)?,
        classes: [(String, Data)],
        inputs: (any AndroidPreparedInputs)?,
        phaseTimer: PhaseTimer?
    ) throws {
        let work = try AndroidBuildTool.makeWorkDirectory()
        defer { try? FileManager.default.removeItem(at: work) }

        let toolchain = try resolveToolchain(options: options)
        guard let androidJar = toolchain.androidJarPath else {
            throw AndroidPackagingError.toolchain(
                AndroidSDKError.platformNotFound("No platforms/android-*/android.jar.").description
            )
        }
        let jar = try JVMJarArchive.emit(
            className: className, classFile: classFile,
            hasMain: hasMain, module: module, classes: classes
        )
        let jarPath = work.appendingPathComponent("classes.jar").path
        try jar.write(to: URL(fileURLWithPath: jarPath))

        let dexArchive = work.appendingPathComponent("dex-output.zip").path
        try runD8(
            toolchain: toolchain, options: options, phaseTimer: phaseTimer,
            output: dexArchive,
            programInputs: [jarPath] + dexProgramInputs(options: options, androidJarPath: androidJar)
                + (inputs?.dexJars ?? []),
            classpathEntries: dexClasspathEntries(options: options, androidJarPath: androidJar)
        )
        try installArtifact(from: dexArchive, to: options.outputPath)
    }

    static func emitAPK(
        options: CompilerOptions,
        className: String,
        classFile: Data,
        hasMain: Bool,
        module: (String, Data)?,
        classes: [(String, Data)],
        linkedResources: (any AndroidPreparedResources)?,
        inputs: (any AndroidPreparedInputs)?,
        phaseTimer: PhaseTimer?
    ) throws {
        let toolchain = try linkedResources?.toolchain ?? resolveToolchain(options: options)
        guard let apksigner = toolchain.apksignerPath else {
            throw AndroidPackagingError.toolchain(
                AndroidSDKError.toolMissing("apksigner").description
            )
        }
        let resources = try linkedResources ?? AndroidResourceLink.prepare(
            options: options.android, toolchain: toolchain, phaseTimer: phaseTimer
        )
        let androidJar = resources.androidJarPath
        let work = resources.directory

        let jar = try JVMJarArchive.emit(
            className: className, classFile: classFile,
            hasMain: hasMain, module: module, classes: classes
        )
        let jarPath = work.appendingPathComponent("classes.jar").path
        try jar.write(to: URL(fileURLWithPath: jarPath))

        let dexDirectory = work.appendingPathComponent("dex", isDirectory: true)
        try FileManager.default.createDirectory(at: dexDirectory, withIntermediateDirectories: true)
        let programInputs = [jarPath] + dexProgramInputs(options: options, androidJarPath: androidJar)
            + (inputs?.dexJars ?? [])
        try runD8(
            toolchain: toolchain, options: options, phaseTimer: phaseTimer,
            output: dexDirectory.path,
            programInputs: programInputs,
            classpathEntries: dexClasspathEntries(options: options, androidJarPath: androidJar)
        )
        let dexFiles = try dexFileNames(in: dexDirectory)
        guard !dexFiles.isEmpty else {
            throw AndroidPackagingError.invalidInput("d8 produced no classes*.dex output.")
        }

        let unsignedAPK = resources.unsignedAPK
        let zip = CommandRunner.resolveExecutable("zip", fallback: "/usr/bin/zip")
        try AndroidBuildTool.run(
            tool: "zip", executable: zip,
            arguments: apkZipArguments(archive: unsignedAPK, entries: dexFiles, store: true),
            currentDirectoryPath: dexDirectory.path,
            phaseTimer: phaseTimer, subPhaseName: "Android/add-dex"
        )

        let staging = work.appendingPathComponent("apk-extra", isDirectory: true)
        let javaResources = try stageJavaResources(from: programInputs, into: staging)
        if !javaResources.isEmpty {
            try AndroidBuildTool.run(
                tool: "zip", executable: zip,
                arguments: apkZipArguments(archive: unsignedAPK, entries: javaResources, store: false),
                currentDirectoryPath: staging.path,
                phaseTimer: phaseTimer, subPhaseName: "Android/add-resources"
            )
        }
        let nativeLibraries = try stageNativeLibraries(
            from: inputs?.nativeLibraryDirectories ?? [], into: staging
        )
        if !nativeLibraries.isEmpty {
            try AndroidBuildTool.run(
                tool: "zip", executable: zip,
                arguments: apkZipArguments(archive: unsignedAPK, entries: nativeLibraries, store: true),
                currentDirectoryPath: staging.path,
                phaseTimer: phaseTimer, subPhaseName: "Android/add-native-libraries"
            )
        }

        var alignedAPK = unsignedAPK
        if let zipalign = toolchain.zipalignPath {
            alignedAPK = work.appendingPathComponent("aligned.apk").path
            try AndroidBuildTool.run(
                tool: "zipalign", executable: zipalign,
                arguments: ["-f", "-p", "4", unsignedAPK, alignedAPK],
                phaseTimer: phaseTimer, subPhaseName: "Android/zipalign"
            )
        }
        let signedAPK = work.appendingPathComponent("app.apk").path
        let signing = try signingInvocation(options: options, phaseTimer: phaseTimer)
        try AndroidBuildTool.run(
            tool: "apksigner", executable: apksigner,
            arguments: ["sign"] + signing.arguments + ["--out", signedAPK, alignedAPK],
            signingEnvironment: signing.environment,
            phaseTimer: phaseTimer, subPhaseName: "Android/apksigner"
        )
        try installArtifact(from: signedAPK, to: options.outputPath)
    }

    static func apkZipArguments(archive: String, entries: [String], store: Bool) -> [String] {
        var arguments = ["-q", "-nw"]
        if store { arguments.append("-0") }
        return arguments + [archive, "--"] + entries
    }

    private static func resolveToolchain(options: CompilerOptions) throws -> AndroidToolchain {
        do {
            return try AndroidSDKLocator.locate(
                sdkPath: options.android.sdkPath,
                buildToolsVersion: options.android.buildToolsVersion,
                compileSdk: options.android.compileSdk
            )
        } catch let error as AndroidSDKError {
            throw AndroidPackagingError.toolchain(error.description)
        }
    }

    private static func dexProgramInputs(options: CompilerOptions, androidJarPath: String?) -> [String] {
        let androidJar = androidJarPath.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }
        return options.jvmClasspath.compactMap { entry in
            let standardized = URL(fileURLWithPath: entry).standardizedFileURL
            if standardized.path == androidJar { return nil }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
                  !isDirectory.boolValue
            else { return nil }
            return standardized.path
        }
    }

    private static func dexClasspathEntries(options: CompilerOptions, androidJarPath: String?) -> [String] {
        let androidJar = androidJarPath.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path
        }
        return options.jvmClasspath.compactMap { entry in
            let standardized = URL(fileURLWithPath: entry).standardizedFileURL
            if standardized.path == androidJar { return nil }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
                  isDirectory.boolValue
            else { return nil }
            return standardized.path
        }
    }

    private static func runD8(
        toolchain: AndroidToolchain,
        options: CompilerOptions,
        phaseTimer: PhaseTimer?,
        output: String,
        programInputs: [String],
        classpathEntries: [String]
    ) throws {
        var arguments = ["--lib"]
        if let androidJar = toolchain.androidJarPath {
            arguments.append(androidJar)
        }
        if let minAPI = options.android.minAPI {
            arguments.append("--min-api")
            arguments.append(String(minAPI))
        }
        arguments.append("--output")
        arguments.append(output)
        for entry in classpathEntries {
            arguments.append("--classpath")
            arguments.append(entry)
        }
        arguments.append(contentsOf: programInputs)
        try AndroidBuildTool.run(
            tool: "d8", executable: toolchain.d8Path,
            arguments: arguments,
            phaseTimer: phaseTimer, subPhaseName: "Android/d8"
        )
    }

    private static func dexFileNames(in directory: URL) throws -> [String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("classes") && $0.hasSuffix(".dex") }
            .sorted()
        return names
    }

    static func stageJavaResources(from jars: [String], into directory: URL) throws -> [String] {
        var written: [String] = []
        var seen: Set<String> = []
        for jar in jars {
            let archive: ZipArchive
            do {
                archive = try ZipArchive(data: Data(contentsOf: URL(fileURLWithPath: jar)))
            } catch {
                throw AndroidPackagingError.invalidInput("Cannot read \(jar): \(error)")
            }
            for entry in archive.entries where !entry.isDirectory && isPackagedJavaResource(entry.name) {
                guard seen.insert(entry.name).inserted else { continue }
                let destination = directory.appendingPathComponent(entry.name)
                try FileManager.default.createDirectory(
                    at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try Data(archive.contents(of: entry)).write(to: destination)
                written.append(entry.name)
            }
        }
        return written
    }

    static func isPackagedJavaResource(_ name: String) -> Bool {
        shouldPackageAndroidJavaResourceWithLean(name)
    }

    static func stageNativeLibraries(from roots: [URL], into directory: URL) throws -> [String] {
        var written: [String] = []
        let fileManager = FileManager.default
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isRegularFileKey]

        func unsafe(_ url: URL) -> AndroidPackagingError {
            .invalidInput("Unsafe Android native library path: \(url.path)")
        }

        func contains(_ root: URL, _ child: URL) -> Bool {
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            return child.path.hasPrefix(prefix) && child.path != root.path
        }

        func isSymlink(_ url: URL) -> Bool {
            (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
        }

        for jni in roots {
            guard !isSymlink(jni) else { throw unsafe(jni) }
            // Foundation may shorten the canonical /private/var ancestor to
            // /var while its directory enumerator returns /private/var. Use
            // the actual POSIX canonical root, without URL standardization,
            // so raw enumerator paths and component checks use one identity.
            guard let root = CompilerFileSystem.canonicalExistingURL(jni),
                  let files = fileManager.enumerator(at: root, includingPropertiesForKeys: Array(keys))
            else { continue }
            for case let file as URL in files {
                let values = try file.resourceValues(forKeys: keys)
                guard values.isSymbolicLink == false else {
                    files.skipDescendants()
                    throw unsafe(file)
                }
                guard file.pathExtension == "so" else { continue }
                guard values.isRegularFile == true else { throw unsafe(file) }
                guard let resolved = CompilerFileSystem.canonicalExistingURL(file),
                      contains(root, resolved), contains(root, file)
                else { throw unsafe(file) }
                let components = Array(file.pathComponents.dropFirst(root.pathComponents.count))
                guard !components.isEmpty,
                      !components.contains("."), !components.contains(".."),
                      file.pathComponents == resolved.pathComponents
                else { throw unsafe(file) }
                let relative = "lib/" + components.joined(separator: "/")
                guard !written.contains(relative) else { continue }

                // Check each destination component, including dangling links,
                // before mkdir/copy can follow it. The staging root may not
                // exist yet when there were no Java resources.
                guard !isSymlink(directory) else { throw unsafe(directory) }
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
                let staging = directory.resolvingSymlinksInPath().standardizedFileURL
                var destination = staging
                for component in ["lib"] + components {
                    destination.appendPathComponent(component)
                    guard !isSymlink(destination),
                          contains(staging, destination.resolvingSymlinksInPath().standardizedFileURL)
                    else { throw unsafe(destination) }
                }
                try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard contains(staging, destination.resolvingSymlinksInPath().standardizedFileURL),
                      !isSymlink(destination)
                else { throw unsafe(destination) }
                try fileManager.copyItem(at: file, to: destination)
                written.append(relative)
            }
        }
        return written
    }

    static func signingInvocation(
        options: CompilerOptions,
        phaseTimer: PhaseTimer?
    ) throws -> (arguments: [String], environment: [String: String]) {
        let android = options.android
        let keystore = android.keystorePath
            ?? NSHomeDirectory() + "/.android/debug.keystore"
        let alias = android.keyAlias ?? "androiddebugkey"
        let storePassword = android.storePassword ?? "android"
        let keyPassword = android.keyPassword ?? storePassword
        let environment = [
            "KSWIFTK_APKSIGN_STORE_PASSWORD": storePassword,
            "KSWIFTK_APKSIGN_KEY_PASSWORD": keyPassword,
        ]
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: keystore) {
            guard android.keystorePath == nil else {
                throw AndroidPackagingError.invalidInput(
                    "--android-keystore does not exist: \(keystore)"
                )
            }
            try generateDebugKeystore(
                path: keystore, alias: alias,
                signingEnvironment: environment,
                phaseTimer: phaseTimer
            )
        }
        return ([
            "--ks", keystore,
            "--ks-key-alias", alias,
            "--ks-pass", "env:KSWIFTK_APKSIGN_STORE_PASSWORD",
            "--key-pass", "env:KSWIFTK_APKSIGN_KEY_PASSWORD",
        ], environment)
    }

    private static func generateDebugKeystore(
        path: String,
        alias: String,
        signingEnvironment: [String: String],
        phaseTimer: PhaseTimer?
    ) throws {
        let directory = URL(fileURLWithPath: path).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let keytool = CommandRunner.resolveExecutable("keytool", fallback: "/usr/bin/keytool")
        try AndroidBuildTool.run(
            tool: "keytool", executable: keytool,
            arguments: [
                "-genkeypair", "-keystore", path, "-storepass:env", "KSWIFTK_APKSIGN_STORE_PASSWORD",
                "-keypass:env", "KSWIFTK_APKSIGN_KEY_PASSWORD", "-alias", alias,
                "-keyalg", "RSA", "-keysize", "2048", "-validity", "10950",
                "-dname", "CN=Android Debug,O=Android,C=US",
            ],
            signingEnvironment: signingEnvironment,
            phaseTimer: phaseTimer, subPhaseName: "Android/keytool"
        )
    }

    private static func installArtifact(from source: String, to destination: String) throws {
        let fileManager = FileManager.default
        let destinationURL = URL(fileURLWithPath: destination).standardizedFileURL
        try fileManager.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }
        do {
            try fileManager.moveItem(atPath: source, toPath: destinationURL.path)
        } catch {
            try fileManager.copyItem(atPath: source, toPath: destinationURL.path)
        }
    }
}

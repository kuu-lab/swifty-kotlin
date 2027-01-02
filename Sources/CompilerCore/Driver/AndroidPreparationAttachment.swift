import Foundation

package struct AndroidToolchain: Sendable {
    package let buildToolsDirectory: URL
    package let d8Path: String
    package let aapt2Path: String?
    package let zipalignPath: String?
    package let apksignerPath: String?
    package let androidJarPath: String?

    package init(
        buildToolsDirectory: URL,
        d8Path: String,
        aapt2Path: String?,
        zipalignPath: String?,
        apksignerPath: String?,
        androidJarPath: String?
    ) {
        self.buildToolsDirectory = buildToolsDirectory
        self.d8Path = d8Path
        self.aapt2Path = aapt2Path
        self.zipalignPath = zipalignPath
        self.apksignerPath = apksignerPath
        self.androidJarPath = androidJarPath
    }
}

/// Linked resources retain their private work directory and unsigned APK
/// through final packaging. App classfiles remain separate from library
/// classfiles so app resources stay eager and library resources are lazy.
package protocol AndroidPreparedResources: AnyObject {
    var toolchain: AndroidToolchain { get }
    var androidJarPath: String { get }
    var directory: URL { get }
    var unsignedAPK: String { get }
    var classFiles: [(String, Data)] { get }
    var libraryClassFiles: [(String, Data)] { get }
}

/// Prepared inputs retain extracted libraries and javac's output until d8
/// and APK assembly finish. Only ordered packaging facts cross the boundary.
package protocol AndroidPreparedInputs: AnyObject {
    var dexJars: [String] { get }
    var nativeLibraryDirectories: [URL] { get }
}

/// The generic compilation context holds the prepared owners through class-
/// bound contracts instead of owning concrete packaging implementations.
/// Their deinitializers still govern the underlying artifact lifetimes.
package struct AndroidPreparationAttachment {
    package let resources: (any AndroidPreparedResources)?
    package let inputs: (any AndroidPreparedInputs)?

    package init(resources: (any AndroidPreparedResources)? = nil,
                 inputs: (any AndroidPreparedInputs)? = nil) {
        self.resources = resources
        self.inputs = inputs
    }

    /// javac uses the same generated app and library declarations, after
    /// explicitly provided classpath entries, in resource link order.
    package var javaResourceClassFiles: [(String, Data)] {
        (resources?.classFiles ?? []) + (resources?.libraryClassFiles ?? [])
    }
}

package enum AndroidPackagingError: Error, CustomStringConvertible {
    case toolchain(String)
    case commandFailed(tool: String, detail: String)
    case invalidInput(String)

    package var description: String {
        switch self {
        case let .toolchain(detail), let .invalidInput(detail): detail
        case let .commandFailed(tool, detail): "\(tool) failed: \(detail)"
        }
    }
}

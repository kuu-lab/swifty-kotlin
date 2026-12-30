import Foundation

/// Linked resources retain their private work directory and unsigned APK
/// through final packaging. App classfiles remain separate from library
/// classfiles because only app resources participate in Sema's fallback.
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

    /// The JVM classpath has already selected app R classes not provided by
    /// a real dependency. Append every library R class in link order.
    package func dexResourceClassFiles(appFallback: [(String, Data)]) -> [(String, Data)] {
        appFallback + (resources?.libraryClassFiles ?? [])
    }
}

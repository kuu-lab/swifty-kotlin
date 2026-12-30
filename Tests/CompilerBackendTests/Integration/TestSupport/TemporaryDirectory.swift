import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

func makeBackendTestTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}


/// The nightly artifact group owns this root and removes it after successful
/// test execution. Foundation does not necessarily honor TMPDIR on Darwin.
/// A normal direct test invocation retains the existing default location.
func stdlibArtifactFixtureTemporaryRoot(
    environment: [String: String] = ProcessInfo.processInfo.environment
) throws -> URL {
    guard let path = environment["KSWIFTK_TEST_ARTIFACT_TMPDIR"] else {
        return FileManager.default.temporaryDirectory
    }
    let components = path.split(separator: "/")
    guard path.hasPrefix("/"), !components.isEmpty,
          !components.contains("."), !components.contains("..")
    else {
        throw CocoaError(.fileReadInvalidFileName, userInfo: [NSFilePathErrorKey: path])
    }
    let attributes = try FileManager.default.attributesOfItem(atPath: path)
    guard attributes[.type] as? FileAttributeType == .typeDirectory,
          (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == UInt32(geteuid()),
          (attributes[.posixPermissions] as? NSNumber)?.uint16Value == 0o700
    else {
        throw CocoaError(.fileReadNoPermission, userInfo: [NSFilePathErrorKey: path])
    }
    return URL(fileURLWithPath: path, isDirectory: true)
}

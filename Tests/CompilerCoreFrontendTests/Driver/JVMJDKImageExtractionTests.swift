@testable import CompilerCore
import Foundation
import Testing

struct JVMJDKImageExtractionTests {
    @Test
    func extractionSurvivesMoreStandardErrorThanThePipeHolds() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("jimage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let jimage = root.appendingPathComponent("jimage")
        try Data(#"""
        #!/bin/sh
        exec /usr/bin/perl -e 'alarm 20; print STDERR "w" x 300000; mkdir "$ARGV[4]/java.base" or die; open F, ">", "$ARGV[4]/java.base/A.class" or die; print F "x"; close F' -- "$@"
        """#.utf8).write(to: jimage)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: jimage.path)

        let classes = try JVMJDKClasspath.extractClasses(
            image: root.appendingPathComponent("modules"), jimage: jimage, patterns: ["glob:**/*.class"]
        )

        #expect(classes.map(\.path) == ["A.class"])
    }
}

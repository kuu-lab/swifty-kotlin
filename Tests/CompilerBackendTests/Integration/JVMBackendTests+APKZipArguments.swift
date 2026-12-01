@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func apkZipTreatsEntryArgumentsAsLiteralPaths() {
        let entries = ["metadata/config[1].txt", "-notes.txt"]
        #expect(AndroidPackaging.apkZipArguments(archive: "/tmp/app.apk", entries: entries, store: false)
            == ["-q", "-nw", "/tmp/app.apk", "--"] + entries)
        #expect(AndroidPackaging.apkZipArguments(archive: "/tmp/app.apk", entries: entries, store: true)
            == ["-q", "-nw", "-0", "/tmp/app.apk", "--"] + entries)
    }
}

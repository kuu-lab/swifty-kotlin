#if canImport(Testing)
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [
        "config.properties", "a/b/c/d/e/f/data.json", "resources/LICENSE.txt",
        "pkg/Example.CLASS", "pkg/Example.class.txt", "pkg//data.txt", "a..b/resources/part..name",
        "資料/日本語/🙂.json", "cafe\u{301}/résumé.txt", "資料／file.txt", "ｌｉｃｅｎｓｅ",
        "dir/.\u{301}config", "dir/_\u{301}config", "dir/backup~\u{301}", "dir/Example.class\u{301}",
        "meta-inf/manifest.mf", "Meta-Inf/maven/g/a/pom.xml", "META-INF",
        "META-INF/Maven/g/a/pom.xml", "META-INF/maven", "META-INF/services/サービス",
        "META-INF//MANIFEST.MF", "META-INF/config.json", "META-INF/services/manifest.mf",
        "META-INF/CERT.RSA\u{301}", "META-INF/services/dir//data.txt",
    ])
    func apkJavaResourceFilterIncludes(_ path: String) {
        #expect(AndroidPackaging.isPackagedJavaResource(path))
    }

    @Test(arguments: [
        "", "/", "//", "/data.txt", "/\u{301}data.txt", "\0", "data\0.txt", "資料/🙂\0.txt",
        "./file.txt", "dir/./file.txt", "../file.txt", "dir//../file.txt", "dir/..",
        "dir/.hidden/file.txt", "dir/_private/file.txt", "dir/backup~/file.txt", "dir/file~",
        "pkg/Example.class", "資料/例.class", "license", "License.txt", "notice", "NOTICE.TXT",
        "META-INF/manifest.mf", "META-INF/index.list", "META-INF/LICENSE", "META-INF/notıce.txt",
        "META-INF/署名.Sf", "META-INF/CERT.RsA", "META-INF/CERT.dſa", "META-INF/CERT.eC",
        "META-INF/app.kotlin_module", "META-INF/app.KOTLIN_MODULE", "META-INF//app.kotlin_module",
        "META-INF/maven/g/a/pom.xml", "META-INF/proguard/rules.pro",
        "META-INF/com.android.tools/r8/rules.pro", "META-INF/versions/9/file.txt",
    ])
    func apkJavaResourceFilterExcludes(_ path: String) {
        #expect(!AndroidPackaging.isPackagedJavaResource(path))
    }

    @Test
    func apkJavaResourceFilterStagesSelectedJarEntries() throws {
        try withWorkspace { root in
            let service = "META-INF/services/app.Plugin"
            let config = "資料/é/config.json"
            let contents = Data("fixture".utf8)
            let jar = try JVMJarArchive.emit(
                className: "app/Fixture", classFile: Data(), hasMain: false,
                classes: [
                    (service, contents), (config, contents), ("META-INF/LICENSE.txt", contents),
                    ("META-INF/versions/9/config.json", contents), ("assets/", Data()),
                ]
            )
            let input = root.appendingPathComponent("fixture.jar")
            try jar.write(to: input)
            let staging = root.appendingPathComponent("apk-extra", isDirectory: true)
            let written = try AndroidPackaging.stageJavaResources(from: [input.path], into: staging)
            #expect(written == [service, config])
            for path in [service, config] {
                #expect(try Data(contentsOf: staging.appendingPathComponent(path)) == contents)
            }
        }
    }
}
#endif

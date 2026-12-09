#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.MavenDependencyResolver")
struct MavenDependencyResolverTests {
    /// A `file://` Maven repository plus an empty download cache.
    private struct Repository {
        let root: URL
        let cache: URL

        func publish(_ coordinate: String, files: [String: String]) throws {
            let parsed = try #require(MavenCoordinate(parsing: coordinate))
            let directory = root.appendingPathComponent(parsed.directory, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for (suffix, contents) in files {
                try Data(contents.utf8).write(to: directory.appendingPathComponent(parsed.fileName(suffix)))
            }
        }

        func resolve(_ roots: [String], offline: Bool = false) throws -> [String] {
            let repositories = MavenRepositorySet(
                repositories: [root.absoluteString], cacheDirectory: cache.path, offline: offline
            )
            return try MavenDependencyResolver(repositories: repositories)
                .resolve(roots.map { try #require(MavenCoordinate(parsing: $0)) })
                .map { "\($0.coordinate)|\($0.file.lastPathComponent)" }
        }
    }

    private func withRepository(_ body: (Repository) throws -> Void) throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("maven-" + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let repository = Repository(
            root: base.appendingPathComponent("repo", isDirectory: true),
            cache: base.appendingPathComponent("cache", isDirectory: true)
        )
        try FileManager.default.createDirectory(at: repository.root, withIntermediateDirectories: true)
        try body(repository)
    }

    private func module(
        _ coordinate: String, file: String? = nil,
        dependencies: [(String, String)] = [], strictDependencies: [(String, String)] = [],
        constraints: [(String, String)] = [], availableAt: String? = nil, platform: String = "androidJvm"
    ) throws -> String {
        let parsed = try #require(MavenCoordinate(parsing: coordinate))
        func entries(_ list: [(String, String)], strict: Bool = false) -> String {
            list.map { module, version in
                let parts = module.split(separator: ":")
                let key = strict ? "strictly" : "requires"
                return #"{"group":"\#(parts[0])","module":"\#(parts[1])","version":{"\#(key)":"\#(version)"}}"#
            }.joined(separator: ",")
        }
        var runtime = #"{"name":"runtime","attributes":{"org.gradle.category":"library","org.gradle.usage":"java-runtime","org.jetbrains.kotlin.platform.type":"\#(platform)"}"#
        if let availableAt, let target = MavenCoordinate(parsing: availableAt) {
            runtime += #","available-at":{"url":"../x","group":"\#(target.module.group)","module":"\#(target.module.artifact)","version":"\#(target.version)"}"#
        } else {
            runtime += #","dependencies":[\#((entries(dependencies) + (entries(dependencies).isEmpty || strictDependencies.isEmpty ? "" : ",") + entries(strictDependencies, strict: true)))],"dependencyConstraints":[\#(entries(constraints))]"#
            if let file {
                runtime += #","files":[{"name":"\#(parsed.fileName(file))","url":"\#(parsed.fileName(file))"}]"#
            }
        }
        runtime += "}"
        // A Kotlin/Native variant must never be picked for an Android build.
        let native = #"{"name":"native","attributes":{"org.gradle.category":"library","org.gradle.usage":"java-runtime","org.jetbrains.kotlin.platform.type":"native"},"files":[{"name":"wrong.klib","url":"wrong.klib"}]}"#
        return #"{"formatVersion":"1.1","variants":[\#(native),\#(runtime)]}"#
    }

    private func variantJSON(
        _ name: String, category: String? = "library", usage: String? = "java-runtime",
        platform: String? = nil, environment: String? = nil, elements: String? = nil, file: String
    ) -> String {
        var pairs: [(String, String)] = []
        if let category { pairs.append(("org.gradle.category", category)) }
        if let usage { pairs.append(("org.gradle.usage", usage)) }
        if let platform { pairs.append(("org.jetbrains.kotlin.platform.type", platform)) }
        if let environment { pairs.append(("org.gradle.jvm.environment", environment)) }
        if let elements { pairs.append(("org.gradle.libraryelements", elements)) }
        let attributes = pairs.map { "\"\($0)\":\"\($1)\"" }.joined(separator: ",")
        return #"{"name":"\#(name)","attributes":{\#(attributes)},"files":[{"name":"\#(file)","url":"\#(file)"}]}"#
    }

    private func moduleWithVariants(_ variants: [String]) -> String {
        #"{"formatVersion":"1.1","variants":[\#(variants.joined(separator: ","))]}"#
    }

    @Test
    func versionOrderingFollowsGradle() {
        #expect(MavenVersion.isNewer("1.10.0", than: "1.9.3"))
        #expect(MavenVersion.isNewer("1.7.8", than: "1.7.8-rc01"))
        #expect(MavenVersion.isNewer("1.8.0-beta01", than: "1.8.0-alpha05"))
        #expect(MavenVersion.isNewer("1.8.0-rc01", than: "1.8.0-beta01"))
        #expect(MavenVersion.isNewer("2.0", than: "1.99.99"))
        #expect(MavenVersion.isNewer("1.0.1", than: "1.0"))
        #expect(MavenVersion.compare("1.0", "1.0") == .orderedSame)
        #expect(MavenCoordinate(parsing: "a:b") == nil)
        #expect(MavenCoordinate(parsing: "androidx.core:core:1.13.1")?.directory == "androidx/core/core/1.13.1")
    }

    @Test
    func tiedVersionsKeepTheFirstCoordinateAndItsFailure() throws {
        try withRepository { repo in
            let available = "g:core:1.0"
            let missing = "g:core:01_00"
            try repo.publish(available, files: [
                ".module": try module(available, file: ".jar"), ".jar": "core",
            ])

            #expect(try repo.resolve([available, missing, "g:core:1.0-rc"]) == [
                "g:core:1.0|core-1.0.jar",
            ])
            do {
                _ = try repo.resolve([missing, available, "g:core:1.0-rc"])
                Issue.record("Expected the missing first candidate to stay selected")
            } catch MavenResolutionError.notFound(let file, let repositories) {
                #expect(file == "core-01_00.pom")
                #expect(repositories == [String(repo.root.absoluteString.dropLast())])
            }
        }
    }

    @Test
    func resolvesMultiplatformRedirectsAndNewestVersion() throws {
        try withRepository { repo in
            // `ui` is a Kotlin Multiplatform root; its Android variant lives in `ui-android`.
            try repo.publish("g:ui:1.0", files: [".module": try module("g:ui:1.0", availableAt: "g:ui-android:1.0")])
            try repo.publish("g:ui-android:1.0", files: [
                ".module": try module("g:ui-android:1.0", file: ".aar",
                                      dependencies: [("g:core", "1.0"), ("org.jetbrains.kotlin:kotlin-stdlib", "1.9.0")]),
                ".aar": "aar",
            ])
            // `extra` asks for a newer `core`; the newest requested version wins.
            try repo.publish("g:extra:1.0", files: [
                ".module": try module("g:extra:1.0", file: ".jar", dependencies: [("g:core", "1.2")]),
                ".jar": "jar",
            ])
            try repo.publish("g:core:1.0", files: [
                ".module": try module("g:core:1.0", file: ".jar", dependencies: [("g:old-only", "1.0")]),
                ".jar": "old",
            ])
            try repo.publish("g:core:1.2", files: [".module": try module("g:core:1.2", file: ".jar"), ".jar": "new"])

            let resolved = try repo.resolve(["g:ui:1.0", "g:extra:1.0"])
            // Breadth-first order (the redirect target follows both roots). The
            // losing core 1.0 contributes nothing (not even its dependency), the
            // `ui` root has no files, and kotlin-stdlib is supplied by the
            // kswiftc runtime instead.
            #expect(resolved == [
                "g:extra:1.0|extra-1.0.jar",
                "g:ui-android:1.0|ui-android-1.0.aar",
                "g:core:1.2|core-1.2.jar",
            ])
        }
    }

    @Test
    func requestAggregationMatchesLegacyForStrictAndTiedSpellings() {
        func requests(_ entries: [(String, Bool)]) -> MavenDependencyResolver.Requests {
            .init(entries: entries.map { .init(version: $0.0, strict: $0.1) })
        }

        let lowerStrict = requests([("2.0", false), ("1.0", true)])
        #expect(lowerStrict.leanSelectedPosition(strictAware: true) == lowerStrict.legacySelectedPosition(strictAware: true))
        #expect(lowerStrict.selected == "1.0")
        #expect(lowerStrict.newest == "2.0")

        let multipleStrict = requests([("3.0", false), ("1.0", true), ("2.0", true), ("2.0", true)])
        #expect(multipleStrict.leanSelectedPosition(strictAware: true) == multipleStrict.legacySelectedPosition(strictAware: true))
        #expect(multipleStrict.selected == "2.0")
        #expect(multipleStrict.leanSelectedPosition(strictAware: true) == 2)

        let tied = requests([("1", false), ("01", false)])
        #expect(tied.leanSelectedPosition(strictAware: true) == tied.legacySelectedPosition(strictAware: true))
        #expect(tied.selected == "1")

        let tiedReversed = requests([("01", false), ("1", false)])
        #expect(tiedReversed.selected == "01")
    }

    @Test
    func strictDependencyWinsEvenWhenLowerThanNormalRequest() throws {
        try withRepository { repo in
            try repo.publish("g:app:1.0", files: [
                ".module": try module("g:app:1.0", file: ".jar", dependencies: [("g:core", "2.0")],
                                      strictDependencies: [("g:core", "1.0")]),
                ".jar": "app",
            ])
            try repo.publish("g:core:1.0", files: [".module": try module("g:core:1.0", file: ".jar"), ".jar": "strict"])
            try repo.publish("g:core:2.0", files: [".module": try module("g:core:2.0", file: ".jar"), ".jar": "normal"])

            #expect(try repo.resolve(["g:app:1.0"]) == [
                "g:app:1.0|app-1.0.jar", "g:core:1.0|core-1.0.jar",
            ])
        }
    }

    @Test
    func runtimeVariantSelectionPrefersAndroidAndKeepsTieOrder() throws {
        try withRepository { repo in
            let android = variantJSON("android", platform: "androidJvm", environment: "android", elements: "aar", file: "core-1.0-android.aar")
            let jvm = variantJSON("jvm", platform: "jvm", environment: "standard-jvm", elements: "jar", file: "core-1.0-jvm.jar")
            try repo.publish("g:core:1.0", files: [
                ".module": moduleWithVariants([jvm, android]),
                "-android.aar": "android", "-jvm.jar": "jvm",
            ])
            #expect(try repo.resolve(["g:core:1.0"]) == ["g:core:1.0|core-1.0-android.aar"])

            let first = variantJSON("first", elements: "jar", file: "tie-1.0-first.jar")
            let second = variantJSON("second", elements: "jar", file: "tie-1.0-second.jar")
            try repo.publish("g:tie:1.0", files: [
                ".module": moduleWithVariants([first, second]),
                "-first.jar": "first", "-second.jar": "second",
            ])
            #expect(try repo.resolve(["g:tie:1.0"]) == ["g:tie:1.0|tie-1.0-first.jar"])
        }
    }

    @Test
    func runtimeVariantSelectionDefaultsOmittedAttributesAndRejectsAllIneligible() throws {
        try withRepository { repo in
            let omitted = variantJSON("omitted", file: "plain-1.0.jar")
            try repo.publish("g:plain:1.0", files: [
                ".module": moduleWithVariants([omitted]), ".jar": "plain",
            ])
            #expect(try repo.resolve(["g:plain:1.0"]) == ["g:plain:1.0|plain-1.0.jar"])

            let badUsage = variantJSON("badUsage", usage: "java-api", file: "bad-1.0.jar")
            let badPlatform = variantJSON("badPlatform", platform: "native", file: "bad-1.0.jar")
            let badElements = variantJSON("badElements", elements: "resources", file: "bad-1.0.jar")
            try repo.publish("g:bad:1.0", files: [".module": moduleWithVariants([badUsage, badPlatform, badElements])])
            do {
                _ = try repo.resolve(["g:bad:1.0"])
                Issue.record("Expected all-ineligible variants to be rejected")
            } catch MavenResolutionError.metadata(_, let detail) {
                #expect(detail == "no Android or JVM runtime variant")
            }
        }
    }

    @Test
    func runtimeVariantLeanPositionsMatchLegacySwift() throws {
        let android = variantJSON("android", platform: "androidJvm", environment: "android", elements: "aar", file: "x-1.0-a.aar")
        let jvm = variantJSON("jvm", platform: "jvm", environment: "standard-jvm", elements: "jar", file: "x-1.0-j.jar")
        let omitted = variantJSON("omitted", file: "x-1.0.jar")
        let tieA = variantJSON("tieA", elements: "jar", file: "x-1.0-a.jar")
        let tieB = variantJSON("tieB", elements: "jar", file: "x-1.0-b.jar")
        let badUsage = variantJSON("badUsage", usage: "java-api", file: "x-1.0.jar")
        let badPlatform = variantJSON("badPlatform", platform: "native", file: "x-1.0.jar")
        let badElements = variantJSON("badElements", elements: "resources", file: "x-1.0.jar")

        for variantsJSON in [[jvm, android], [omitted], [tieA, tieB], [badUsage, badPlatform, badElements]] {
            let data = Data(moduleWithVariants(variantsJSON).utf8)
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            let variants = try #require(object["variants"] as? [[String: Any]])
            #expect(
                MavenDependencyResolver.leanRuntimeVariantSelection(variants)
                    == .some(MavenDependencyResolver.legacyRuntimeVariantSelection(variants))
            )
        }
    }

    @Test
    func dependencyConstraintsAlignModulesAlreadyInTheGraph() throws {
        try withRepository { repo in
            try repo.publish("g:app:1.0", files: [
                ".module": try module("g:app:1.0", file: ".jar", dependencies: [("g:runtime", "1.0")],
                                      constraints: [("g:runtime", "1.5"), ("g:unrelated", "9.0")]),
                ".jar": "app",
            ])
            try repo.publish("g:runtime:1.5", files: [".module": try module("g:runtime:1.5", file: ".jar"), ".jar": "rt"])

            #expect(try repo.resolve(["g:app:1.0"]) == ["g:app:1.0|app-1.0.jar", "g:runtime:1.5|runtime-1.5.jar"])
        }
    }

    @Test
    func pomPropertyExpansionMatchesLegacyBoundaryCases() {
        func legacyExpand(_ text: String, properties: [String: String]) -> String {
            var result = text
            for _ in 0..<8 {
                guard let start = result.range(of: "${"),
                      let end = result.range(of: "}", range: start.upperBound..<result.endIndex) else { break }
                let key = String(result[start.upperBound..<end.lowerBound])
                guard let value = properties[key] else { break }
                result.replaceSubrange(start.lowerBound..<end.upperBound, with: value)
            }
            return result
        }
        func expectExpansion(_ text: String, properties: [String: String], sourceLocation: Testing.SourceLocation = #_sourceLocation) {
            #expect(
                LeanParser.mavenPOMExpansion(text, properties: properties) == legacyExpand(text, properties: properties),
                sourceLocation: sourceLocation
            )
        }

        expectExpansion("prefix-${unknown}-${known}", properties: ["known": "x"])
        expectExpansion("${c0}", properties: [
            "c0": "${c1}", "c1": "${c2}", "c2": "${c3}", "c3": "${c4}",
            "c4": "${c5}", "c5": "${c6}", "c6": "${c7}", "c7": "done",
        ])
        expectExpansion("${d0}", properties: [
            "d0": "${d1}", "d1": "${d2}", "d2": "${d3}", "d3": "${d4}",
            "d4": "${d5}", "d5": "${d6}", "d6": "${d7}", "d7": "${d8}", "d8": "done",
        ])
        expectExpansion("${cycleA}", properties: ["cycleA": "${cycleB}", "cycleB": "${cycleA}"])
        expectExpansion("${self}", properties: ["self": "${self}"])
        expectExpansion("unclosed-${known", properties: ["known": "x"])
    }

    @Test
    func pomFallbackInheritsParentPropertiesAndManagedVersions() throws {
        try withRepository { repo in
            try repo.publish("g:parent:3", files: [".pom": """
                <project><groupId>g</groupId><artifactId>parent</artifactId><version>3</version>
                  <packaging>pom</packaging>
                  <properties><lib.version>2.1</lib.version></properties>
                  <dependencyManagement><dependencies>
                    <dependency><groupId>g</groupId><artifactId>managed</artifactId><version>${lib.version}</version></dependency>
                  </dependencies></dependencyManagement>
                </project>
                """])
            try repo.publish("g:legacy:1.0", files: [
                ".pom": """
                    <project>
                      <parent><groupId>g</groupId><artifactId>parent</artifactId><version>3</version></parent>
                      <artifactId>legacy</artifactId><version>1.0</version><packaging>aar</packaging>
                      <dependencies>
                        <dependency><groupId>${project.groupId}</groupId><artifactId>managed</artifactId></dependency>
                        <dependency><groupId>g</groupId><artifactId>tests</artifactId><version>1</version><scope>test</scope></dependency>
                        <dependency><groupId>g</groupId><artifactId>opt</artifactId><version>1</version><optional>true</optional></dependency>
                      </dependencies>
                    </project>
                    """,
                ".aar": "aar",
            ])
            try repo.publish("g:managed:2.1", files: [
                ".pom": "<project><groupId>g</groupId><artifactId>managed</artifactId><version>2.1</version></project>",
                ".jar": "jar",
            ])

            #expect(try repo.resolve(["g:legacy:1.0"]) == [
                "g:legacy:1.0|legacy-1.0.aar", "g:managed:2.1|managed-2.1.jar",
            ])
            // Everything is now cached, including the `.module` misses.
            try FileManager.default.removeItem(at: repo.root)
            #expect(try repo.resolve(["g:legacy:1.0"], offline: true).count == 2)
        }
    }

    @Test
    func pomInheritsParentDependenciesAndImportsBOMs() throws {
        try withRepository { repo in
            try repo.publish("g:bom:1", files: [".pom": """
                <project><groupId>g</groupId><artifactId>bom</artifactId><version>1</version><packaging>pom</packaging>
                  <dependencyManagement><dependencies>
                    <dependency><groupId>g</groupId><artifactId>helper</artifactId><version>2</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>pinned</artifactId><version>9</version></dependency>
                  </dependencies></dependencyManagement>
                </project>
                """])
            try repo.publish("g:parent:1", files: [".pom": """
                <project><groupId>g</groupId><artifactId>parent</artifactId><version>1</version><packaging>pom</packaging>
                  <dependencies>
                    <dependency><groupId>g</groupId><artifactId>inherited</artifactId><version>1</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>overridden</artifactId><version>1</version></dependency>
                  </dependencies>
                </project>
                """])
            try repo.publish("g:widget:1", files: [
                ".pom": """
                    <project>
                      <parent><groupId>g</groupId><artifactId>parent</artifactId><version>1</version></parent>
                      <artifactId>widget</artifactId>
                      <dependencyManagement><dependencies>
                        <dependency><groupId>g</groupId><artifactId>pinned</artifactId><version>3</version></dependency>
                        <dependency><groupId>g</groupId><artifactId>bom</artifactId><version>1</version><type>pom</type><scope>import</scope></dependency>
                      </dependencies></dependencyManagement>
                      <dependencies>
                        <dependency><groupId>g</groupId><artifactId>helper</artifactId></dependency>
                        <dependency><groupId>g</groupId><artifactId>pinned</artifactId></dependency>
                        <dependency><groupId>g</groupId><artifactId>overridden</artifactId><version>2</version></dependency>
                      </dependencies>
                    </project>
                    """,
                ".jar": "widget",
            ])
            for coordinate in ["g:inherited:1", "g:overridden:2", "g:helper:2", "g:pinned:3"] {
                let artifact = try #require(MavenCoordinate(parsing: coordinate)).module.artifact
                try repo.publish(coordinate, files: [
                    ".pom": "<project><groupId>g</groupId><artifactId>\(artifact)</artifactId><version>0</version></project>",
                    ".jar": artifact,
                ])
            }
            // Parent dependencies are inherited unless the child redeclares them,
            // imported BOM versions apply, and the POM's own management wins over the BOM.
            #expect(Set(try repo.resolve(["g:widget:1"])) == [
                "g:widget:1|widget-1.jar", "g:inherited:1|inherited-1.jar", "g:overridden:2|overridden-2.jar",
                "g:helper:2|helper-2.jar", "g:pinned:3|pinned-3.jar",
            ])
        }
    }

    @Test
    func managedVersionsUseChildParentAndFirstBOMPrecedence() throws {
        try withRepository { repo in
            try repo.publish("g:parent:1", files: [".pom": """
                <project><groupId>g</groupId><artifactId>parent</artifactId><version>1</version><packaging>pom</packaging>
                  <dependencyManagement><dependencies>
                    <dependency><groupId>g</groupId><artifactId>contest</artifactId><version>1</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>parent-only</artifactId><version>2</version></dependency>
                  </dependencies></dependencyManagement>
                </project>
                """])
            try repo.publish("g:bom1:1", files: [".pom": """
                <project><groupId>g</groupId><artifactId>bom1</artifactId><version>1</version><packaging>pom</packaging>
                  <dependencyManagement><dependencies>
                    <dependency><groupId>g</groupId><artifactId>contest</artifactId><version>5</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>parent-only</artifactId><version>6</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>helper</artifactId><version>7</version></dependency>
                  </dependencies></dependencyManagement>
                </project>
                """])
            try repo.publish("g:bom2:1", files: [".pom": """
                <project><groupId>g</groupId><artifactId>bom2</artifactId><version>1</version><packaging>pom</packaging>
                  <dependencyManagement><dependencies>
                    <dependency><groupId>g</groupId><artifactId>contest</artifactId><version>8</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>parent-only</artifactId><version>9</version></dependency>
                    <dependency><groupId>g</groupId><artifactId>helper</artifactId><version>10</version></dependency>
                  </dependencies></dependencyManagement>
                </project>
                """])
            try repo.publish("g:widget:1", files: [
                ".pom": """
                    <project>
                      <parent><groupId>g</groupId><artifactId>parent</artifactId><version>1</version></parent>
                      <artifactId>widget</artifactId><version>1</version>
                      <dependencyManagement><dependencies>
                        <dependency><groupId>g</groupId><artifactId>contest</artifactId><version>3</version></dependency>
                        <dependency><groupId>g</groupId><artifactId>bom1</artifactId><version>1</version><type>pom</type><scope>import</scope></dependency>
                        <dependency><groupId>g</groupId><artifactId>bom2</artifactId><version>1</version><type>pom</type><scope>import</scope></dependency>
                      </dependencies></dependencyManagement>
                      <dependencies>
                        <dependency><groupId>g</groupId><artifactId>contest</artifactId></dependency>
                        <dependency><groupId>g</groupId><artifactId>parent-only</artifactId></dependency>
                        <dependency><groupId>g</groupId><artifactId>helper</artifactId></dependency>
                      </dependencies>
                    </project>
                    """,
                ".jar": "widget",
            ])
            for coordinate in ["g:contest:3", "g:parent-only:2", "g:helper:7"] {
                let artifact = try #require(MavenCoordinate(parsing: coordinate)).module.artifact
                try repo.publish(coordinate, files: [
                    ".pom": "<project><groupId>g</groupId><artifactId>\(artifact)</artifactId><version>0</version></project>",
                    ".jar": artifact,
                ])
            }
            #expect(Set(try repo.resolve(["g:widget:1"])) == [
                "g:widget:1|widget-1.jar", "g:contest:3|contest-3.jar",
                "g:parent-only:2|parent-only-2.jar", "g:helper:7|helper-7.jar",
            ])
        }
    }

    @Test
    func unfetchableMetadataOfALosingVersionIsNotFatal() throws {
        try withRepository { repo in
            try repo.publish("g:app:1", files: [
                ".module": try module("g:app:1", file: ".jar", dependencies: [("g:core", "1"), ("g:bridge", "1")]),
                ".jar": "app",
            ])
            try repo.publish("g:core:1", files: [
                ".module": try module("g:core:1", file: ".jar", dependencies: [("g:obsolete", "1")]), ".jar": "old",
            ])
            try repo.publish("g:bridge:1", files: [
                ".module": try module("g:bridge:1", file: ".jar", dependencies: [("g:core", "2")]), ".jar": "bridge",
            ])
            try repo.publish("g:core:2", files: [".module": try module("g:core:2", file: ".jar"), ".jar": "new"])
            // g:obsolete:1 is published nowhere, but only core 1 (which loses) needs it.
            #expect(try repo.resolve(["g:app:1"]) == [
                "g:app:1|app-1.jar", "g:core:2|core-2.jar", "g:bridge:1|bridge-1.jar",
            ])
        }
    }

    @Test
    func metadataCannotNameFilesOutsideTheCache() throws {
        try withRepository { repo in
            func isInvalidCoordinate(_ body: () throws -> Void) -> Bool {
                do { try body() } catch MavenResolutionError.invalidCoordinate { return true } catch {}
                return false
            }
            // A dependency coordinate climbing out of its directory.
            try repo.publish("g:evil:1", files: [".module": try module("g:evil:1", file: ".jar", dependencies: [("../../g:escape", "1")])])
            #expect(isInvalidCoordinate { _ = try repo.resolve(["g:evil:1"]) })
            let resolver = MavenDependencyResolver(repositories: MavenRepositorySet(
                repositories: [repo.root.absoluteString], cacheDirectory: repo.cache.path, offline: false
            ))
            let escaping = MavenCoordinate(module: MavenModuleID(group: "g", artifact: "x"), version: "../../1")
            #expect(isInvalidCoordinate { _ = try resolver.resolve([escaping]) })
            // A file URL climbing out of the version directory is not an artifact.
            try repo.publish("g:files:1", files: [".module": """
                {"formatVersion":"1.1","variants":[{"name":"runtime","attributes":{"org.gradle.category":"library",\
                "org.gradle.usage":"java-runtime"},"files":[{"name":"x","url":"files-1/../../../../escape.jar"}]}]}
                """])
            #expect(try repo.resolve(["g:files:1"]).isEmpty)
        }
    }

    @Test
    func continuesAfterMissingMetadataSoALaterRequestCanReplaceIt() throws {
        try withRepository { repo in
            try repo.publish("g:bridge:1", files: [
                ".module": try module("g:bridge:1", file: ".jar", dependencies: [("g:core", "2")]),
                ".jar": "bridge",
            ])
            try repo.publish("g:core:2", files: [
                ".module": try module("g:core:2", file: ".jar", dependencies: [("g:child", "1")]),
                ".jar": "core",
            ])
            try repo.publish("g:child:1", files: [".module": try module("g:child:1", file: ".jar"), ".jar": "child"])

            #expect(try repo.resolve(["g:core:1", "g:bridge:1"]) == [
                "g:core:2|core-2.jar", "g:bridge:1|bridge-1.jar", "g:child:1|child-1.jar",
            ])
        }
    }

    @Test
    func missingArtifactsAndOfflineMissesAreReported() throws {
        try withRepository { repo in
            #expect(throws: MavenResolutionError.self) { try repo.resolve(["g:absent:1.0"]) }
            #expect(throws: MavenResolutionError.self) { try repo.resolve(["g:other:1.0"], offline: true) }
        }
    }
}

private extension MavenDependencyResolver.Requests {
        func legacySelectedPosition(strictAware: Bool) -> Int {
            let strictOnly = strictAware && entries.contains(where: \.strict)
            var best: Int?
            for (index, entry) in entries.enumerated() {
                if strictOnly && !entry.strict { continue }
                guard let current = best else {
                    best = index
                    continue
                }
                if MavenVersion.isNewer(entry.version, than: entries[current].version) {
                    best = index
                }
            }
            guard let best else { preconditionFailure("Requests always contain their initial request") }
            return best
        }
}

private extension MavenDependencyResolver {
    static func legacyRuntimeVariantSelection(_ variants: [[String: Any]]) -> Int? {
        variants.indices.compactMap { index in
            runtimeScore(variants[index]).map { (index, $0) }
        }.max(by: { $0.1 < $1.1 })?.0
    }

    private static func runtimeScore(_ variant: [String: Any]) -> Int? {
        let attributes = variant["attributes"] as? [String: Any] ?? [:]
        func value(_ key: String) -> String? { attributes[key] as? String }
        guard value("org.gradle.category") ?? "library" == "library",
              value("org.gradle.usage") == "java-runtime" else { return nil }
        var score = 0
        switch value("org.jetbrains.kotlin.platform.type") {
        case "androidJvm": score += 4
        case "jvm": score += 2
        case nil: score += 1
        default: return nil
        }
        switch value("org.gradle.jvm.environment") {
        case "android": score += 2
        case "standard-jvm": score -= 1
        default: break
        }
        if value("org.gradle.libraryelements") ?? "jar" != "jar" && value("org.gradle.libraryelements") != "aar" {
            return nil
        }
        return score
    }
}
#endif

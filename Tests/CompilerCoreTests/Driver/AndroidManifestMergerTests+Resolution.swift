@testable import CompilerCore
import Foundation
import Testing

extension AndroidManifestMergerTests {
    @Test
    func resolvesPlaceholdersAndQualifiesClassAttributesBeforeMerging() throws {
        let app = try AndroidXMLElement.parse(Data("""
            <manifest xmlns:android="http://schemas.android.com/apk/res/android">
                <application android:name="App" android:backupAgent=".Backup">
                    <activity android:name="lib.pkg.Shared" android:label="App label" />
                    <receiver android:name="${applicationId}.Receiver" />
                </application>
            </manifest>
            """.utf8))
        let library = try AndroidXMLElement.parse(Data("""
            <manifest package="lib.pkg">
                <application android:name="Ignored">
                    <activity android:name=".Shared" android:label="Library label" android:exported="true" />
                    <activity-alias android:name="Alias" android:targetActivity=".Shared" />
                    <service android:name=".\u{0301}Worker" android:process=".remote"
                             android:label="${applicationId}/${applicationId}" />
                    <receiver android:name="" />
                    <provider android:name="other.pkg.Provider" android:authorities="${applicationId}.provider">
                        <meta-data android:name="LocalName" android:value="${applicationId}" />
                    </provider>
                </application>
                <instrumentation android:name="Runner" android:targetPackage="${applicationId}" />
                <uses-permission android:name="BarePermission" />
            </manifest>
            """.utf8))
        let fallback = try AndroidXMLElement.parse(Data("""
            <manifest><application><service android:name="Worker" /></application></manifest>
            """.utf8))

        let merged = AndroidManifestMerger.merge(
            app: app, namespace: "app.ns", applicationID: "app.id",
            libraries: [("lib.pkg", library), (nil, fallback)]
        )

        let application = try #require(merged.child("application"))
        #expect(application[attribute: "android:name"] == "app.ns.App")
        #expect(application[attribute: "android:backupAgent"] == "app.ns.Backup")
        let activity = try #require(application.child("activity"))
        #expect(application.children("activity").count == 1)
        #expect(activity[attribute: "android:name"] == "lib.pkg.Shared")
        #expect(activity[attribute: "android:label"] == "App label")
        #expect(activity[attribute: "android:exported"] == "true")
        let alias = try #require(application.child("activity-alias"))
        #expect(alias[attribute: "android:name"] == "lib.pkg.Alias")
        #expect(alias[attribute: "android:targetActivity"] == "lib.pkg.Shared")
        #expect(application.children("service").compactMap { $0[attribute: "android:name"] } == [
            "lib.pkg..\u{0301}Worker", "app.ns.Worker",
        ])
        #expect(application.child("service")?[attribute: "android:process"] == ".remote")
        #expect(application.child("service")?[attribute: "android:label"] == "app.id/app.id")
        #expect(application.children("receiver").compactMap { $0[attribute: "android:name"] } == ["app.id.Receiver", ""])
        let provider = try #require(application.child("provider"))
        #expect(provider[attribute: "android:name"] == "other.pkg.Provider")
        #expect(provider[attribute: "android:authorities"] == "app.id.provider")
        #expect(provider.child("meta-data")?[attribute: "android:name"] == "LocalName")
        #expect(provider.child("meta-data")?[attribute: "android:value"] == "app.id")
        #expect(merged.child("instrumentation")?[attribute: "android:name"] == "lib.pkg.Runner")
        #expect(merged.child("instrumentation")?[attribute: "android:targetPackage"] == "app.id")
        #expect(merged.child("uses-permission")?[attribute: "android:name"] == "BarePermission")
    }

    @Test(arguments: ["cafe\u{0301}.app", "", "${applicationId}", ".\u{0301}"])
    func preservesFoundationMatchesAndClassifiesAfterReplacement(applicationID: String) throws {
        let placeholder = "${applicationId}"
        let values = [
            placeholder, placeholder + "Worker", placeholder + placeholder,
            placeholder + "\u{0301}", "\u{0600}" + placeholder, placeholder + "\u{200D}",
            "😀" + placeholder + "e\u{0301}", "${ApplicationId}", "A.\u{0301}B", "A.B",
        ]
        let app = try AndroidXMLElement.parse(Data("""
            <manifest><application>
            \(values.map { "<service android:name=\"\($0)\" android:label=\"\($0)\" />" }.joined())
            </application></manifest>
            """.utf8))
        let namespace = "app.ns"
        let merged = AndroidManifestMerger.merge(
            app: app, namespace: namespace, applicationID: applicationID, libraries: []
        )
        let services = try #require(merged.child("application")).children("service")
        try #require(services.count == values.count)
        for (value, service) in zip(values, services) {
            let substituted = value.replacingOccurrences(of: placeholder, with: applicationID)
            let qualified: String
            if substituted.hasPrefix(".") {
                qualified = namespace + substituted
            } else if !substituted.contains("."), !substituted.isEmpty {
                qualified = namespace + "." + substituted
            } else {
                qualified = substituted
            }
            let actualLabel = try #require(service[attribute: "android:label"])
            let actualName = try #require(service[attribute: "android:name"])
            #expect(actualLabel.utf8.elementsEqual(substituted.utf8))
            #expect(actualName.utf8.elementsEqual(qualified.utf8))
        }
    }
}

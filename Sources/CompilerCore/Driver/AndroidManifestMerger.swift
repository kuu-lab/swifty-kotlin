import Foundation

/// Merges library manifests into the app manifest, covering the part of
/// AGP's manifest merger that AndroidX libraries rely on:
///
/// - `${applicationId}` placeholders resolve to the application ID
///   (`androidx.startup` authorities, AndroidX Core's dynamic receiver
///   permission).
/// - Relative component names (`.Foo`) expand against the declaring
///   manifest's package before merging, so they keep their meaning.
/// - Elements match on tag plus `android:name`; matching elements merge
///   their attributes (the app, then earlier libraries, win) and children
///   recursively. This is how several libraries contribute `<meta-data>`
///   to the one `androidx.startup.InitializationProvider`.
/// - `tools:node="remove"` in the app manifest drops the matching library
///   element; other `tools:` markers are stripped from the output.
///
/// `<uses-sdk>` and version attributes come from the build options through
/// aapt2 flags, so library `<uses-sdk>` elements are ignored.
package enum AndroidManifestMerger {
    private static let toolsNamespace = "http://schemas.android.com/tools"
    /// Elements that occur once per parent; they merge with no name.
    private static let singletons: Set<String> = ["application", "queries", "uses-sdk", "supports-screens"]
    /// Attributes holding a class name that may be package-relative.
    private static let classAttributes = ["android:name", "android:targetActivity", "android:backupAgent"]
    private static let componentTags: Set<String> = [
        "activity", "activity-alias", "service", "receiver", "provider", "application", "instrumentation",
    ]

    package static func merge(
        app: AndroidXMLElement,
        namespace: String,
        applicationID: String,
        libraries: [(package: String?, manifest: AndroidXMLElement)]
    ) -> AndroidXMLElement {
        let merged = app.copy()
        if merged[attribute: "package"] == nil { merged[attribute: "package"] = namespace }
        let toolsPrefix = Self.toolsPrefix(of: merged)
        var removals: Set<String> = []
        // Library keys are compared after expansion, so the app's must be too.
        resolve(merged, package: namespace, applicationID: applicationID)
        collectRemovals(merged, toolsPrefix: toolsPrefix, path: "", into: &removals)

        let leanContext = LeanMergeContext(appRoot: merged, removals: removals)
        for library in libraries {
            let manifest = library.manifest.copy()
            strip(manifest, toolsPrefix: Self.toolsPrefix(of: manifest))
            resolve(manifest, package: library.package ?? namespace, applicationID: applicationID)
            for child in manifest.children where child.name != "uses-sdk" {
                if let context = leanContext, context.mergeChild(child, into: merged) {
                    continue
                }
                mergeChild(child, into: merged, path: "", removals: removals)
            }
        }
        strip(merged, toolsPrefix: toolsPrefix)
        return merged
    }

    private static func toolsPrefix(of root: AndroidXMLElement) -> String? {
        root.attributes.first { $0.0.hasPrefix("xmlns:") && $0.1 == toolsNamespace }
            .map { String($0.0.dropFirst("xmlns:".count)) }
    }

    private static func key(_ element: AndroidXMLElement) -> String {
        if singletons.contains(element.name) { return element.name }
        if let name = element[attribute: "android:name"] { return element.name + "|" + name }
        // Nameless elements (`<intent-filter>`, `<data>`) only deduplicate
        // when they are identical.
        return element.name + "|" + element.serialized()
    }

    /// Interning context for the Lean merge path: keys, strings, and the
    /// removal paths as key-id lists, all captured before any mutation.
    private final class LeanMergeContext {
        private var keyIDs: [String: UInt64] = [:]
        private var keyStrings: [UInt64: String] = [:]
        private var stringIDs: [String: UInt64] = [:]
        private var idStrings: [UInt64: String] = [:]
        private let removalPaths: [[UInt64]]

        init?(appRoot: AndroidXMLElement, removals: Set<String>) {
            var keyTable: [String: UInt64] = [:]
            var keyInverse: [UInt64: String] = [:]
            func keyID(of key: String) -> UInt64 {
                if let existing = keyTable[key] { return existing }
                let assigned = UInt64(keyTable.count + 1)
                keyTable[key] = assigned
                keyInverse[assigned] = key
                return assigned
            }
            // Collect structural paths once over the unmutated tree.
            var allPaths: [[UInt64]] = []
            func collectPaths(_ element: AndroidXMLElement, path: [UInt64]) {
                for sub in element.children {
                    let subPath = path + [keyID(of: AndroidManifestMerger.key(sub))]
                    allPaths.append(subPath)
                    collectPaths(sub, path: subPath)
                }
            }
            collectPaths(appRoot, path: [])
            var paths: [[UInt64]] = []
            for removal in removals {
                guard let match = allPaths.first(where: { ids in
                    ids.compactMap { keyInverse[$0] }.map { "/" + $0 }.joined() == removal
                }) else { return nil }
                paths.append(match)
            }
            keyIDs = keyTable
            keyStrings = keyInverse
            removalPaths = paths
        }

        private func keyID(of key: String) -> UInt64 {
            if let existing = keyIDs[key] { return existing }
            let assigned = UInt64(keyIDs.count + 1)
            keyIDs[key] = assigned
            keyStrings[assigned] = key
            return assigned
        }

        private func stringID(of value: String) -> UInt64 {
            if let existing = stringIDs[value] { return existing }
            let assigned = UInt64(stringIDs.count + 1)
            stringIDs[value] = assigned
            idStrings[assigned] = value
            return assigned
        }

        private func encode(_ element: AndroidXMLElement, into input: inout [UInt64]) {
            input.append(keyID(of: AndroidManifestMerger.key(element)))
            input.append(stringID(of: element.name))
            input.append(UInt64(element.attributes.count))
            for (attr, value) in element.attributes {
                input.append(stringID(of: attr))
                input.append(stringID(of: value))
            }
            input.append(UInt64(element.children.count))
            for sub in element.children {
                encode(sub, into: &input)
            }
        }

        private func nodeCount(_ element: AndroidXMLElement) -> UInt64 {
            element.children.reduce(1) { $0 + nodeCount($1) }
        }

        /// Runs the Lean merge for one library child. Returns false when the
        /// path is unavailable or decoding fails; the caller falls back.
        func mergeChild(_ child: AndroidXMLElement, into parent: AndroidXMLElement) -> Bool {
            var input: [UInt64] = [nodeCount(child) + nodeCount(parent) + 2, UInt64(removalPaths.count)]
            for path in removalPaths {
                input.append(UInt64(path.count))
                input.append(contentsOf: path)
            }
            encode(child, into: &input)
            encode(parent, into: &input)
            guard let output = LeanParser.manifestMerge(input) else { return false }
            var pos = 0
            func decode() -> AndroidXMLElement? {
                guard pos + 4 <= output.count else { return nil }
                pos += 1 // keyId — merge-internal
                let nameId = output[pos]; pos += 1
                let attrCount = Int(output[pos]); pos += 1
                guard let name = idStrings[nameId] else { return nil }
                var attrs: [(String, String)] = []
                for _ in 0 ..< attrCount {
                    guard pos + 2 <= output.count,
                          let k = idStrings[output[pos]],
                          let v = idStrings[output[pos + 1]] else { return nil }
                    attrs.append((k, v))
                    pos += 2
                }
                guard pos < output.count else { return nil }
                let childCount = Int(output[pos]); pos += 1
                let node = AndroidXMLElement(name: name, attributes: attrs)
                for _ in 0 ..< childCount {
                    guard let sub = decode() else { return nil }
                    node.children.append(sub)
                }
                return node
            }
            guard let mergedTree = decode() else { return false }
            parent.attributes = mergedTree.attributes
            parent.children = mergedTree.children
            return true
        }
    }

    private static func mergeChild(
        _ child: AndroidXMLElement, into parent: AndroidXMLElement, path: String, removals: Set<String>
    ) {
        let childKey = key(child)
        let childPath = path + "/" + childKey
        guard !removals.contains(childPath) else { return }
        guard let existing = parent.children.first(where: { key($0) == childKey }) else {
            parent.children.append(child)
            return
        }
        for (attribute, value) in child.attributes where existing[attribute: attribute] == nil {
            existing[attribute: attribute] = value
        }
        for grandchild in child.children {
            mergeChild(grandchild, into: existing, path: childPath, removals: removals)
        }
    }

    private static func collectRemovals(
        _ element: AndroidXMLElement, toolsPrefix: String?, path: String, into removals: inout Set<String>
    ) {
        guard let toolsPrefix else { return }
        for child in element.children {
            let childPath = path + "/" + key(child)
            if child[attribute: toolsPrefix + ":node"] == "remove" { removals.insert(childPath) }
            collectRemovals(child, toolsPrefix: toolsPrefix, path: childPath, into: &removals)
        }
        element.children.removeAll { $0[attribute: toolsPrefix + ":node"] == "remove" }
    }

    private static func resolve(_ element: AndroidXMLElement, package: String, applicationID: String) {
        for index in element.attributes.indices {
            var value = element.attributes[index].1
                .replacingOccurrences(of: "${applicationId}", with: applicationID)
            if componentTags.contains(element.name), classAttributes.contains(element.attributes[index].0) {
                if value.hasPrefix(".") {
                    value = package + value
                } else if !value.contains("."), !value.isEmpty {
                    value = package + "." + value
                }
            }
            element.attributes[index].1 = value
        }
        for child in element.children { resolve(child, package: package, applicationID: applicationID) }
    }

    private static func strip(_ element: AndroidXMLElement, toolsPrefix: String?) {
        guard let toolsPrefix else { return }
        element.attributes.removeAll { $0.0.hasPrefix(toolsPrefix + ":") || $0.0 == "xmlns:" + toolsPrefix }
        for child in element.children { strip(child, toolsPrefix: toolsPrefix) }
    }
}

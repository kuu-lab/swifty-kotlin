import Foundation

package enum AndroidResourceInputSelection: UInt8 {
    case none = 0
    case base = 1
    case overlay = 2
}

package struct AndroidResourceOverlayPlan: Equatable {
    package let resourceInputOrder: [Int]
    package let extraPackageIndices: [Int]
    package let appResourceInput: AndroidResourceInputSelection
    package let generatesR: Bool
}

/// Runs the typed Lean overlay planner. Package strings cross the boundary as
/// canonical UTF-8 comparison keys; Lean returns original resource-library
/// positions so the emitted `--extra-packages` value keeps the manifest's
/// spelling while ordering and deduplication remain in Lean.
package func androidResourceOverlayPlanWithLean(
    resourcePackages: [String?],
    appPackage: String,
    hasAppResources: Bool
) -> AndroidResourceOverlayPlan {
    func bytes(for package: String) -> [UInt8] {
        Array(package.precomposedStringWithCanonicalMapping.utf8)
    }

    var words: [UInt64] = [UInt64(resourcePackages.count)]
    for package in resourcePackages {
        guard let package else {
            words.append(0)
            words.append(0)
            continue
        }
        let packageBytes = bytes(for: package)
        words.append(1)
        words.append(UInt64(packageBytes.count))
        words.append(contentsOf: packageBytes.map(UInt64.init))
    }
    let appBytes = bytes(for: appPackage)
    words.append(UInt64(appBytes.count))
    words.append(contentsOf: appBytes.map(UInt64.init))

    let result = requireLeanResult(LeanParser.runScan(
        AndroidResourceOverlayInput(words: words, hasAppResources: hasAppResources)
    ))
    precondition(result.valid, "Invalid Lean Android resource overlay input")
    precondition(result.appResourceInput <= AndroidResourceInputSelection.overlay.rawValue)
    let inputCount = Int(result.inputCount)
    let extraPackageCount = Int(result.extraPackageCount)
    precondition(
        result.selections.count == inputCount + extraPackageCount,
        "Malformed Lean Android resource overlay selection"
    )
    let selections = result.selections.map(Int.init)
    return AndroidResourceOverlayPlan(
        resourceInputOrder: Array(selections.prefix(inputCount)),
        extraPackageIndices: Array(selections.dropFirst(inputCount)),
        appResourceInput: AndroidResourceInputSelection(rawValue: result.appResourceInput) ?? .none,
        generatesR: result.generatesR
    )
}

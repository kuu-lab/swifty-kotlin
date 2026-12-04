@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibFunctionTypeShapeLeanParityTests {
    @Test
    func allValidShapesMatchLegacySwift() {
        for arity in 0 ... 255 {
            for (prefix, isSuspend) in [("kotlin.Function", false), ("kotlin.coroutines.SuspendFunction", true)] {
                let name = "\(prefix)\(arity)"
                let shape = KlibFunctionTypeShape(classifierName: name)
                let legacy = LegacyKlibFunctionTypeShape(classifierName: name)
                #expect(shape?.arity == legacy?.arity, Comment(rawValue: name))
                #expect(shape?.isSuspend == legacy?.isSuspend, Comment(rawValue: name))
                #expect(shape?.arity == arity, Comment(rawValue: name))
                #expect(shape?.isSuspend == isSuspend, Comment(rawValue: name))
            }
        }
    }

    @Test(arguments: [
        "kotlin.Function", "kotlin.coroutines.SuspendFunction",
        "kotlin.Function00", "kotlin.Function01", "kotlin.coroutines.SuspendFunction000",
        "kotlin.Function256", "kotlin.coroutines.SuspendFunction256",
        "kotlin.Function999999999999999999999999999999",
        "kotlin.Function-1", "kotlin.Function+1", "kotlin.Function 1", "kotlin.Function1.0",
        "kotlin.Function١", "kotlin.Function１", "kotlin.Function1\u{301}",
        "kotlin.Function1x", "kotlin.coroutines.SuspendFunctionx1",
        "kotlin.function1", "kotlin.coroutines.SuspendFunctionality1",
        "kotlin.Functionality1", "Function1", "kotlin.coroutines.intrinsics.SuspendFunction1",
        "",
    ])
    func invalidShapesMatchLegacySwift(name: String) {
        let shape = KlibFunctionTypeShape(classifierName: name)
        let legacy = LegacyKlibFunctionTypeShape(classifierName: name)
        #expect(shape?.arity == legacy?.arity, Comment(rawValue: name))
        #expect(shape?.isSuspend == legacy?.isSuspend, Comment(rawValue: name))
        #expect(shape == nil, Comment(rawValue: name))
    }

    @Test
    func nearPrefixAndBoundaryNamesMatchLegacySwift() {
        var names: [String] = []
        for arity in [0, 1, 9, 10, 22, 23, 99, 100, 254, 255, 256, 257] {
            names.append("kotlin.Function\(arity)")
            names.append("kotlin.coroutines.SuspendFunction\(arity)")
            names.append("kotlin.Function0\(arity)")
            names.append("kotlin.coroutines.SuspendFunction0\(arity)")
        }
        for name in names {
            let shape = KlibFunctionTypeShape(classifierName: name)
            let legacy = LegacyKlibFunctionTypeShape(classifierName: name)
            #expect(shape?.arity == legacy?.arity, Comment(rawValue: name))
            #expect(shape?.isSuspend == legacy?.isSuspend, Comment(rawValue: name))
        }
    }
}

/// The pre-migration Swift implementation, kept for differential coverage.
private struct LegacyKlibFunctionTypeShape {
    let arity: Int
    let isSuspend: Bool

    init?(classifierName: String) {
        let prefixes = [("kotlin.Function", false), ("kotlin.coroutines.SuspendFunction", true)]
        guard let (prefix, isSuspend) = prefixes.first(where: { classifierName.hasPrefix($0.0) }) else { return nil }
        let suffix = String(classifierName.dropFirst(prefix.count))
        guard !suffix.isEmpty, suffix.allSatisfy({ $0.isASCII && $0.isNumber }),
              let arity = Int(suffix), arity <= 255, String(arity) == suffix else { return nil }
        self.arity = arity
        self.isSuspend = isSuspend
    }
}

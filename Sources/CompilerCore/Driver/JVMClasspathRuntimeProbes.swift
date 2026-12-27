import Foundation

/// Runtime capabilities negotiated from imported classfile metadata.
/// These describe linkage contracts, not package-name guesses.
enum JVMClasspathRuntimeCapability: Hashable, Sendable {
    case compose
    case metro
}

struct JVMClasspathRuntimeProbe: Sendable {
    enum ClassifierKind: Sendable {
        case present
        case interface
        case annotation

        func matches(_ info: JVMClassInfo) -> Bool {
            switch self {
            case .present: true
            case .interface: info.isInterface
            case .annotation: info.isAnnotation
            }
        }
    }

    struct InstanceMethod: Sendable {
        let name: String
        let descriptor: String
    }

    struct Classifier: Sendable {
        let name: String
        let kind: ClassifierKind
        var instanceMethods: [InstanceMethod] = []

        func matches(in classes: [String: JVMClassInfo]) -> Bool {
            guard let info = classes[name], kind.matches(info) else { return false }
            return instanceMethods.allSatisfy { requirement in
                info.methods.contains {
                    $0.name == requirement.name && $0.descriptor == requirement.descriptor && !$0.isStatic
                }
            }
        }
    }

    let capability: JVMClasspathRuntimeCapability
    let classifiers: [Classifier]
    let lazyPackagePrefix: String

    func matches(in classes: [String: JVMClassInfo]) -> Bool {
        classifiers.allSatisfy { $0.matches(in: classes) }
    }

    static let builtins: [Self] = [
        .init(
            capability: .compose,
            classifiers: [
                .init(name: JVMCompose.composer, kind: .interface, instanceMethods: [
                    .init(name: JVMCompose.begin, descriptor: "(I)V"),
                    .init(name: JVMCompose.end, descriptor: "()V"),
                ]),
                .init(name: ComposePlugin.composableFQName.replacingOccurrences(of: ".", with: "/"), kind: .annotation),
            ],
            lazyPackagePrefix: "androidx/compose/"
        ),
        .init(
            capability: .metro,
            classifiers: [
                .init(name: JVMMetro.facade, kind: .present),
                .init(name: JVMMetro.package + "DependencyGraph", kind: .annotation),
                .init(name: JVMMetro.package + "DependencyGraph$Factory", kind: .annotation),
            ],
            lazyPackagePrefix: JVMMetro.package
        ),
    ]
}

import Foundation
import RuntimeABI

public struct KmAnnotation: Codable, Equatable, Sendable {
    public let className: String
    public let arguments: [String]

    public init(className: String, arguments: [String] = []) {
        self.className = className
        self.arguments = arguments
    }
}

public struct KmValueParameter: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case instance
        case extensionReceiver
        case value
        case context

        init(runtimeKind: Int) {
            switch RuntimeKParameterKind(runtimeKind: runtimeKind) {
            case .instance: self = .instance
            case .extensionReceiver: self = .extensionReceiver
            case .value: self = .value
            case .context: self = .context
            }
        }
    }

    public let name: String?
    public let type: String?
    public let isOptional: Bool
    public let kind: Kind

    public init(
        name: String? = nil,
        type: String? = nil,
        isOptional: Bool = false,
        kind: Kind = .value
    ) {
        self.name = name
        self.type = type
        self.isOptional = isOptional
        self.kind = kind
    }
}

public struct KmFunction: Codable, Equatable, Sendable {
    public let name: String
    public let returnType: String?
    public let valueParameters: [KmValueParameter]
    public let annotations: [KmAnnotation]
    public let isSuspend: Bool
    public let typeSignature: String?

    public init(
        name: String,
        returnType: String? = nil,
        valueParameters: [KmValueParameter] = [],
        annotations: [KmAnnotation] = [],
        isSuspend: Bool = false,
        typeSignature: String? = nil
    ) {
        self.name = name
        self.returnType = returnType
        self.valueParameters = valueParameters
        self.annotations = annotations
        self.isSuspend = isSuspend
        self.typeSignature = typeSignature
    }
}

public struct KmConstructor: Codable, Equatable, Sendable {
    public let name: String
    public let valueParameters: [KmValueParameter]
    public let annotations: [KmAnnotation]
    public let isPrimary: Bool
    public let visibility: String?
    public let declaringClassName: String?

    public init(
        name: String = "<init>",
        valueParameters: [KmValueParameter] = [],
        annotations: [KmAnnotation] = [],
        isPrimary: Bool = false,
        visibility: String? = nil,
        declaringClassName: String? = nil
    ) {
        self.name = name
        self.valueParameters = valueParameters
        self.annotations = annotations
        self.isPrimary = isPrimary
        self.visibility = visibility
        self.declaringClassName = declaringClassName
    }
}

public struct KmCompilerPluginMetadata: Codable, Equatable, Sendable {
    public let pluginId: String
    public let version: String?
    public let data: [String: String]

    public init(
        pluginId: String,
        version: String? = nil,
        data: [String: String] = [:]
    ) {
        self.pluginId = pluginId
        self.version = version
        self.data = data
    }
}

public struct KotlinMetadata: Codable, Equatable, Sendable {
    public let functions: [KmFunction]
    public let constructors: [KmConstructor]
    public let annotations: [KmAnnotation]
    public let compilerPlugins: [KmCompilerPluginMetadata]

    public init(
        functions: [KmFunction] = [],
        constructors: [KmConstructor] = [],
        annotations: [KmAnnotation] = [],
        compilerPlugins: [KmCompilerPluginMetadata] = []
    ) {
        self.functions = functions
        self.constructors = constructors
        self.annotations = annotations
        self.compilerPlugins = compilerPlugins
    }
}

extension KmValueParameter {
    init(_ box: RuntimeKParameterBox) {
        let resolvedName = runtimeStringFromRaw(box.nameRaw)
        let resolvedType = runtimeStringFromRaw(box.typeRaw)
        self.init(
            name: resolvedName?.isEmpty == true ? nil : resolvedName,
            type: resolvedType?.isEmpty == true ? nil : resolvedType,
            isOptional: box.isOptional,
            kind: Kind(runtimeKind: box.kind)
        )
    }
}

extension KmFunction {
    init(_ box: RuntimeKFunctionBox, annotations: [KmAnnotation] = []) {
        let parameters = box.parameterRaws.compactMap(runtimeKParameterBox(from:)).map(KmValueParameter.init)
        self.init(
            name: runtimeStringFromRaw(box.nameRaw) ?? "",
            returnType: runtimeStringFromRaw(box.returnTypeRaw),
            valueParameters: parameters,
            annotations: annotations,
            isSuspend: box.isSuspend,
            typeSignature: runtimeStringFromRaw(box.typeStringRaw)
        )
    }
}

extension KmConstructor {
    init(_ box: RuntimeKConstructorBox, annotations: [KmAnnotation] = []) {
        let parameters = box.parameterNameRaws.map { raw in
            KmValueParameter(name: runtimeStringFromRaw(raw), type: nil, isOptional: false, kind: .value)
        }
        let declaringClassName = runtimeKClassBox(from: box.declaringClassRaw)?.metadata?.qualifiedName
            ?? runtimeStringFromRaw(box.returnTypeRaw)
        self.init(
            name: runtimeStringFromRaw(box.nameRaw) ?? "<init>",
            valueParameters: parameters,
            annotations: annotations,
            isPrimary: box.isPrimary,
            visibility: runtimeStringFromRaw(box.visibilityRaw),
            declaringClassName: declaringClassName
        )
    }
}

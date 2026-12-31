import Foundation

extension LLVMCAPIBindings {
    struct NativeDefinitions {
        let layout: String
        let signatures: [String: String]

        static func physicalName(_ name: String, layout: String) -> String? {
            if name.utf8.first == 1 { return String(name.dropFirst()) }
            switch layout.split(separator: "-").first(where: { $0.hasPrefix("m:") }) {
            case "m:o": return "_" + name
            case "m:e": return name
            default: return nil
            }
        }
    }

    func nativeDefinitions(_ module: LLVMModuleRef) -> NativeDefinitions? {
        typealias Value = @convention(c) (OpaquePointer?) -> OpaquePointer?
        typealias Number = @convention(c) (OpaquePointer?) -> UInt32
        typealias ABIAlignment = @convention(c) (OpaquePointer?, LLVMTypeRef?) -> UInt32
        typealias Flag = @convention(c) (OpaquePointer?) -> Int32
        typealias Layout = @convention(c) (LLVMModuleRef?) -> UnsafePointer<CChar>?
        typealias Name = @convention(c) (LLVMValueRef?, UnsafeMutablePointer<Int>?) -> UnsafePointer<CChar>?
        typealias PrintType = @convention(c) (LLVMTypeRef?) -> UnsafeMutablePointer<CChar>?
        typealias AttributeKind = @convention(c) (UnsafePointer<CChar>?, Int) -> UInt32
        typealias Attribute = @convention(c) (LLVMValueRef?, UInt32, UInt32) -> OpaquePointer?
        let api = nativeSymbolResolver
        guard let getLayout = api.optional("LLVMGetDataLayoutStr", as: Layout.self),
              let rawLayout = getLayout(module),
              let moduleLayout = api.optional("LLVMGetModuleDataLayout", as: Value.self),
              let targetLayout = moduleLayout(module),
              let abiAlignment = api.optional("LLVMABIAlignmentOfType", as: ABIAlignment.self),
              let getName = api.optional("LLVMGetValueName2", as: Name.self),
              let declaration = api.optional("LLVMIsDeclaration", as: Flag.self),
              let getType = api.optional("LLVMGlobalGetValueType", as: Value.self),
              let printType = api.optional("LLVMPrintTypeToString", as: PrintType.self),
              let pointerSpace = api.optional("LLVMGetPointerAddressSpace", as: Number.self),
              let function = api.optional("LLVMIsAFunction", as: Value.self),
              let variable = api.optional("LLVMIsAGlobalVariable", as: Value.self),
              let alias = api.optional("LLVMIsAGlobalAlias", as: Value.self),
              let target = api.optional("LLVMAliasGetAliasee", as: Value.self),
              let callingConvention = api.optional("LLVMGetFunctionCallConv", as: Number.self),
              let parameterCount = api.optional("LLVMCountParams", as: Number.self),
              let attributeKind = api.optional("LLVMGetEnumAttributeKindForName", as: AttributeKind.self),
              let attribute = api.optional("LLVMGetEnumAttributeAtIndex", as: Attribute.self),
              let alignment = api.optional("LLVMGetAlignment", as: Number.self),
              let constant = api.optional("LLVMIsGlobalConstant", as: Flag.self),
              let tlsMode = api.optional("LLVMGetThreadLocalMode", as: Number.self),
              let typeOfFn else { return nil }
        let layout = String(cString: rawLayout)
        guard !layout.isEmpty, layout.utf8.count <= 4096,
              NativeDefinitions.physicalName("x", layout: layout) != nil else { return nil }
        let attributeNames = ["zeroext", "signext", "inreg", "sret", "byval", "byref", "inalloca",
                              "preallocated", "nest", "swiftself", "swiftasync", "swifterror"]
        let unsupportedAttributes = attributeNames.map { attributeKind($0, $0.utf8.count) }.filter { $0 != 0 }
        func signature(_ symbol: LLVMValueRef) -> String? {
            var value = symbol
            if alias(value) != nil {
                guard let underlying = target(value), function(underlying) != nil || variable(underlying) != nil,
                      getType(underlying) == getType(value)
                else { return nil }
                value = underlying
            }
            guard declaration(value) == 0, let type = getType(value),
                  let address = typeOfFn(symbol), let raw = printType(type) else { return nil }
            defer { disposeMessageFn(raw) }
            let spelling = String(cString: raw)
            guard !spelling.contains("%"), spelling.utf8.count <= 4096 else { return nil }
            let space = pointerSpace(address)
            if function(value) != nil {
                for index in 0 ... parameterCount(value) {
                    if unsupportedAttributes.contains(where: { attribute(value, index, $0) != nil }) {
                        return nil
                    }
                }
                return "function \(space) \(callingConvention(value)) \(spelling)"
            }
            guard variable(value) != nil else { return nil }
            let explicit = alignment(value)
            let effective = explicit == 0 ? abiAlignment(targetLayout, type) : explicit
            return "global \(space) \(tlsMode(value)) \(effective) \(constant(value)) \(spelling)"
        }

        var signatures: [String: String] = [:]
        for kind in ["Function", "Global", "GlobalAlias"] {
            guard let first = api.optional("LLVMGetFirst" + kind, as: Value.self),
                  let next = api.optional("LLVMGetNext" + kind, as: Value.self)
            else { return nil }
            var current = first(module)
            while let symbol = current {
                current = next(symbol)
                if kind != "GlobalAlias", declaration(symbol) != 0 { continue }
                var length = 0
                guard let name = getName(symbol, &length), length > 0, length <= 65536,
                      let spelling = String(bytes: UnsafeRawBufferPointer(start: name, count: length), encoding: .utf8),
                      let physical = NativeDefinitions.physicalName(spelling, layout: layout),
                      let descriptor = signature(symbol) else { continue }
                guard signatures.updateValue(descriptor, forKey: physical) == nil else { return nil }
            }
        }
        return NativeDefinitions(layout: layout, signatures: signatures)
    }
}

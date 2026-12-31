import Foundation
import CompilerCore

struct JVMMethodCode {
    let name: UInt16
    let descriptor: UInt16
    let access: UInt16
    let code: Data
    let stack: UInt16
    let locals: UInt16
    let frames: Data?
    var exceptions: [(UInt16, UInt16, UInt16, UInt16)] = []
    var declaredExceptions: [String] = []
    var signature: String? = nil
    var annotations: [JVMAnnotation] = []
    var parameterAnnotations: [[JVMAnnotation]] = []
    var typeParameters: [JVMTypeParameter] = []
    var javaParameters: [JVMMethodParameter] = []
    var annotationDefault: JVMAnnotationValue? = nil
    var isDeprecated = false
}

final class JVMMethodEmitter {
    let function: JVMFunction
    let owner: String
    let pool: JVMConstantPool
    private let escapesInline: Bool
    private let compactLocals: Bool
    var assembler = JVMAssembler()
    var handlerStacks: [Int: String] = [:]
    var preservedHandlerSlots: [Int: Set<Int>] = [:]
    var allocationOffsets: [Int: Int] = [:]
    var maxStack = 4
    var uninitialized: [Int: Int] = [:]
    var frameUninitialized: [Int: [Int: Int]] = [:]
    var inlineAllocations: [Int: String] = [:]

    init(function: JVMFunction, owner: String, pool: JVMConstantPool, escapesInline: Bool = false, optimization: OptimizationLevel = .O0) {
        self.function = function; self.owner = owner; self.pool = pool
        self.escapesInline = escapesInline
        compactLocals = optimization == .O2
    }
    // InlineOnly is a Kotlin source-visibility contract, not a private Kotlin declaration.
    // Keep JVMFunction's logical visibility for metadata; hide only the real implementation method.
    // Synthetic helpers may be referenced from externally inlined bytecode and must remain accessible.
    private func physicalAccess(_ access: UInt16) -> UInt16 {
        guard function.isInline, !function.isSynthetic, !function.isMetadataHidden,
              !function.isConstructor, !function.isAbstract, access & 0x1000 == 0,
              function.annotations.contains(where: { $0.descriptor == "Lkotlin/internal/InlineOnly;" })
        else { return access }
        return access & ~UInt16(0x0007) | 0x0012
    }

    private func sanitizeVarargs(_ access: UInt16) -> UInt16 {
        // Lowerings can append physical parameters (for example, a suspend
        // Continuation), so only the final emitted signature may keep ACC_VARARGS.
        access & 0x80 != 0 && function.reference.parameters.last?.descriptor.hasPrefix("[") != true
            ? access & 0xFF7F
            : access
    }
    private func local(_ value: JVMValue, base: UInt8, compactBase: UInt8) {
        guard value.type.stackType != .unit else { return }
        let family = familyOffset(value.type)
        let slot = value.slot
        // JVMS §6.5 gives each load/store family four single-byte forms.
        // For long and double the index is the first slot of the pair.
        // Select the encoding before the assembler records any later PCs.
        if compactLocals, (0...3).contains(slot) {
            assembler.code.u1(compactBase + 4 * family + UInt8(slot))
            return
        }
        let opcode = base + family
        if slot > 255 { assembler.code.u1(0xC4); assembler.code.u1(opcode); assembler.code.u2(UInt16(slot)) }
        else { assembler.code.u1(opcode); assembler.code.u1(UInt8(slot)) }
    }
    func familyOffset(_ type: JVMValueType) -> UInt8 {
        switch type.stackType {
        case .long: 1
        case .float: 2
        case .double: 3
        case .string, .reference, .unsignedArray: 4
        default: 0
        }
    }
    func load(_ value: JVMValue) {
        local(value, base: 0x15, compactBase: 0x1A)
    }
    func store(_ value: JVMValue) {
        local(value, base: 0x36, compactBase: 0x3B)
    }
    func invoke(_ owner: String, _ name: String, _ descriptor: String, staticBody: Bool = true) throws {
        assembler.code.u1(staticBody ? 0xB8 : 0xB6)
        assembler.code.u2(try pool.member(10, owner: owner, name: name, descriptor: descriptor))
    }
    func mask(_ bits: Int32) throws {
        assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.int(bits))); assembler.code.u1(0x7E)
    }
    func narrow(_ type: JVMValueType) throws {
        guard let opcode = LeanJVMNumericConversion.narrowingOpcode(for: type) else {
            throw JVMEmissionError.limit("Unable to load the Lean JVM narrowing opcode.")
        }
        if opcode != 0 { assembler.code.u1(opcode) }
    }
    private func numericConversion(_ from: JVMValueType, _ to: JVMValueType) throws {
        guard let plan = LeanJVMNumericConversion.plan(from: from, to: to) else {
            throw JVMEmissionError.limit("Unable to load the Lean JVM numeric conversion plan.")
        }
        for step in plan.steps {
            switch step {
            case let .opcode(opcode): assembler.code.u1(opcode)
            case .mask8: try mask(255)
            case .mask16: try mask(65535)
            case .mask32:
                assembler.code.u1(0x14)
                assembler.code.u2(try pool.constant(.long(4294967295)))
                assembler.code.u1(0x7F)
            case .uintToDouble: try invoke("kotlin/UnsignedKt", "uintToDouble", "(I)D")
            case .ulongToDouble: try invoke("kotlin/UnsignedKt", "ulongToDouble", "(J)D")
            case .doubleToUInt: try invoke("kotlin/UnsignedKt", "doubleToUInt", "(D)I")
            case .doubleToULong: try invoke("kotlin/UnsignedKt", "doubleToULong", "(D)J")
            }
        }
        if !plan.supported { throw JVMEmissionError.limit("Unsupported JVM numeric conversion.") }
    }
    func conversion(_ from: JVMValueType, _ to: JVMValueType) throws {
        if from.referenceName == nil, to.referenceName == nil {
            try numericConversion(from, to)
            return
        }
        if from == to { return }
        let sourceArray: Bool = { if case .unsignedArray = from { return true }; return false }()
        let targetArray: Bool = { if case .unsignedArray = to { return true }; return false }()
        if let target = to.referenceName, !targetArray {
            if let name = from.boxName {
                if sourceArray && target.hasPrefix("[") {
                    if !to.isNullable && from.isNullable {
                        try invoke("java/util/Objects", "requireNonNull", "(Ljava/lang/Object;)Ljava/lang/Object;")
                        assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(to.descriptor))
                    }
                    return
                }
                try invoke(name, from.unsignedName == nil ? "valueOf" : "box-impl", "(" + from.descriptor + ")L" + name + ";")
                if target != "java/lang/Object" && target != name { assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(target)) }
                return
            }
            if !to.isNullable && from.isNullable {
                try invoke("java/util/Objects", "requireNonNull", "(Ljava/lang/Object;)Ljava/lang/Object;")
            }
            if target != "java/lang/Object" { assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(target)) }
            return
        }
        if from.referenceName != nil && !sourceArray {
            if targetArray && from.referenceName?.hasPrefix("[") == true {
                if !to.isNullable && from.isNullable {
                    try invoke("java/util/Objects", "requireNonNull", "(Ljava/lang/Object;)Ljava/lang/Object;")
                }
                assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(to.descriptor)); return
            }
            guard let name = to.boxName else { throw JVMEmissionError.limit("Unsupported JVM unboxing conversion.") }
            let method: String
            if to.unsignedName != nil { method = "unbox-impl" }
            else { method = to == .char ? "charValue" : (to == .int ? "intValue" : String(name.split(separator: "/").last!).lowercased() + "Value") }
            assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(name))
            try invoke(name, method, "()" + to.descriptor, staticBody: false)
            return
        }
        if (sourceArray || targetArray) && !to.isNullable && from.isNullable {
            try invoke("java/util/Objects", "requireNonNull", "(Ljava/lang/Object;)Ljava/lang/Object;")
            assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo(to.descriptor))
        }
    }
    func emit() throws -> JVMMethodCode {
        if function.isAbstract {
            return JVMMethodCode(name: try pool.utf8(function.reference.name), descriptor: try pool.utf8(function.reference.descriptor), access: sanitizeVarargs((function.access ?? 0x0401) | (function.isHiddenByDeprecation ? 0x1000 : 0)), code: Data(), stack: 0, locals: 0, frames: nil, exceptions: [], signature: function.genericSignature)
        }
        if function.isConstructor { uninitialized[0] = -1 }
        // Fixed-type, eagerly initialized scratch locals keep all CFG joins
        // verifier-compatible. Source definite-assignment checks happen in Sema.
        for parameter in function.locals.prefix(function.parameterCount) where function.checksParameters && parameter.type.referenceName != nil && (!parameter.type.isNullable || function.definitelyNotNullParameterSlots.contains(parameter.slot)) && (function.owner == nil || parameter.slot != 0 || function.access == nil) {
            load(parameter)
            if function.isInline {
                // Kotlin's bytecode inliner removes this recognized check when
                // replacing a function parameter with the caller's lambda body.
                assembler.code.u1(0x13)
                assembler.code.u2(try pool.constant(.string("parameter")))
                assembler.code.u1(0xB8)
                assembler.code.u2(try pool.member(10, owner: "kotlin/jvm/internal/Intrinsics", name: "checkNotNullParameter", descriptor: "(Ljava/lang/Object;Ljava/lang/String;)V"))
            } else {
                assembler.code.u1(0xB8)
                assembler.code.u2(try pool.member(10, owner: "java/util/Objects", name: "requireNonNull", descriptor: "(Ljava/lang/Object;)Ljava/lang/Object;"))
                assembler.code.u1(0x57)
            }
        }
        for value in function.locals.dropFirst(function.parameterCount) {
            let opcode: UInt8
            switch value.type.stackType {
            case .long: opcode = 0x09
            case .float: opcode = 0x0B
            case .double: opcode = 0x0E
            case .string, .reference, .unsignedArray: opcode = 0x01
            default: opcode = 0x03
            }
            assembler.code.u1(opcode); store(value)
        }
        let usesCanonicalPairs = escapesInline && !function.isInline && !function.isConstructor && function.handlers.isEmpty
        var index = 0
        while index < function.instructions.count {
            let instruction = function.instructions[index]
            if usesCanonicalPairs,
               index + 1 < function.instructions.count,
               case let .allocate(name, object) = instruction,
               case let .foreignCall(method, receiver?, arguments, result) = function.instructions[index + 1],
               method.isConstructor, method.owner == name, !method.isStatic, !method.isInterface,
               receiver.slot == object.slot, receiver.type == object.type, result == nil,
               !arguments.contains(where: { $0.slot == object.slot })
            {
                // Kotlin regenerates the escaping anonymous class's methods
                // while inlining its factory, even when a method is not inline.
                // NEW must flow directly into invokespecial, not through a
                // scratch local. Adjacent IR pairs already evaluated every
                // argument; no effects, labels, or handler edges separate them.
                try emitCanonicalConstruction(name, receiver: receiver, method: method, arguments: arguments)
                index += 2
            } else {
                try emit(instruction)
                index += 1
            }
            for offset in assembler.frames where frameUninitialized[offset] == nil { frameUninitialized[offset] = uninitialized }
        }
        let code = try assembler.finish()
        let frames = try stackMaps(codeSize: code.count)
        return JVMMethodCode(
            name: try pool.utf8(function.reference.name), descriptor: try pool.utf8(function.reference.descriptor),
            access: sanitizeVarargs(physicalAccess(function.access ?? (function.isPrivate ? 0x000A : 0x0009)) | (function.typeParameters.contains(where: \.isReified) || function.isHiddenByDeprecation ? 0x1000 : 0) | (function.isSynchronized ? 0x0020 : 0)), code: code, stack: UInt16(maxStack),
            locals: UInt16(function.locals.last.map { $0.slot + $0.type.width } ?? 0), frames: frames,
            exceptions: try { () throws -> [(UInt16, UInt16, UInt16, UInt16)] in
                let planned = LeanExceptionGuardPlanner.planTable(function.handlers.map {
                    (assembler.labels[$0.start], assembler.labels[$0.end], assembler.labels[$0.handler])
                })
                guard case let .entries(entries) = planned else { throw JVMEmissionError.limit("Invalid JVM exception range.") }
                return try entries.map { entry in
                    (UInt16(entry.start), UInt16(entry.end), UInt16(entry.handler), try function.handlers[entry.sourceIndex].type.map(pool.classInfo) ?? 0)
                }
            }(), signature: function.genericSignature
        )
    }
    private func emitCanonicalConstruction(_ name: String, receiver: JVMValue, method: JVMForeignMethod, arguments: [JVMValue]) throws {
        assembler.code.u1(0xBB); assembler.code.u2(try pool.classInfo(name)); assembler.code.u1(0x59)
        for argument in arguments { load(argument) }
        assembler.code.u1(0xB7); assembler.code.u2(try pool.member(10, owner: method.owner, name: method.name, descriptor: method.descriptor))
        store(receiver)
        maxStack = max(maxStack, LeanMaxStackPlanner.requirement(base: 2, widths: arguments.map(\.type.width)))
    }
    func inlineSuspendResult(key: String, physicalKey: String, result: JVMValue) throws {
        let object: JVMValueType = .reference("java/lang/Object", nullable: true)
        guard let representation = function.inlineSuspendValueResults[key] ?? function.inlineSuspendValueResults[physicalKey] else { try conversion(object, result.type); return }
        let name = representation.boxed.referenceName!
        // Kotlin keeps this conversion on the resumed (boxed) path only.
        // The initial call already returns the raw reference storage.
        try inlineSuspendMarker(8)
        if representation.boxed.isNullable {
            assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: representation.adapterOwner ?? name, name: "$unboxSuspend$inline", descriptor: "(Ljava/lang/Object;)Ljava/lang/Object;"))
        } else {
            try conversion(object, representation.boxed)
            assembler.code.u1(0xB6); assembler.code.u2(try pool.member(10, owner: name, name: "unbox-impl", descriptor: "()" + representation.underlying.descriptor))
            try conversion(representation.underlying, object)
        }
        // The coroutine transformer consumes this exact trailing CHECKCAST
        // together with marker 9. Keep it even though the JVM cast is redundant.
        assembler.code.u1(0xC0); assembler.code.u2(try pool.classInfo("java/lang/Object"))
        try inlineSuspendMarker(9)
        if representation.boxed.isNullable {
            assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: representation.adapterOwner ?? name, name: "$boxSuspend$inline", descriptor: "(Ljava/lang/Object;)L" + name + ";"))
        } else {
            try conversion(object, representation.underlying)
            assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: name, name: "box-impl", descriptor: "(" + representation.underlying.descriptor + ")L" + name + ";"))
        }
        try conversion(representation.boxed, result.type)
    }
    func inlineSuspendMarker(_ id: Int32) throws {
        assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.int(id)))
        assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: "kotlin/jvm/internal/InlineMarker", name: "mark", descriptor: "(I)V"))
    }
    func emit(_ instruction: JVMInstruction) throws {
        switch instruction {
        case let .inlineFinallyMarker(depth, start):
            assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.int(Int32(depth))))
            assembler.code.u1(0xB8)
            assembler.code.u2(try pool.member(10, owner: "kotlin/jvm/internal/InlineMarker", name: start ? "finallyStart" : "finallyEnd", descriptor: "(I)V"))
        case let .reifiedOperation(op, name, input, result):
            if let input { load(input) }
            assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.int(Int32(op))))
            assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.string(name)))
            assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: "kotlin/jvm/internal/Intrinsics", name: "reifiedOperationMarker", descriptor: "(ILjava/lang/String;)V"))
            if op == 4 { assembler.code.u1(0x13); assembler.code.u2(try pool.classInfo("java/lang/Object")) }
            else if op == 0 {
                let descriptor = String((result.type.referenceName ?? "[Ljava/lang/Object;").dropFirst())
                let component = descriptor.hasPrefix("L") ? String(descriptor.dropFirst().dropLast()) : descriptor
                assembler.code.u1(0xBD); assembler.code.u2(try pool.classInfo(component))
            }
            else { assembler.code.u1(op == 3 ? 0xC1 : 0xC0); assembler.code.u2(try pool.classInfo(op == 3 ? "java/lang/Object" : (result.type.referenceName ?? "java/lang/Object"))) }
            store(result)
        case let .classLiteral(name, result):
            let index = try pool.classInfo(name)
            if index <= 255 { assembler.code.u1(0x12); assembler.code.u1(UInt8(index)) }
            else { assembler.code.u1(0x13); assembler.code.u2(index) }
            store(result)
        case .callableSignature: throw JVMEmissionError.limit("Unresolved JVM callable signature.")
        case let .constant(constant, result):
            if case .null = constant { assembler.code.u1(0x01) }
            else if case let .boolean(b) = constant { assembler.code.u1(b ? 0x04 : 0x03) }
            else {
                assembler.code.u1(result.type.width == 2 ? 0x14 : 0x13)
                assembler.code.u2(try pool.constant(constant))
            }
            if case .int = constant { try narrow(result.type) }
            store(result)
        case let .copy(source, result): load(source); try conversion(source.type, result.type); store(result)
        case let .unary(op, source, result):
            load(source)
            if op == .not { assembler.code.u1(0x04); assembler.code.u1(0x82) }
            else if op == .unaryMinus {
                let opcode: UInt8 = source.type.stackType == .int ? 0x74 : (source.type.stackType == .long ? 0x75 : (source.type == .float ? 0x76 : 0x77))
                assembler.code.u1(opcode)
            }
            try narrow(result.type); store(result)
        case let .binary(op, left, right, result): try binary(op, left, right, result)
        case let .referenceCompare(op, left, right, result):
            load(left); load(right); try comparison(op == .equal ? 0xA5 : 0xA6, result)
        case let .call(ref, arguments, result):
            if let continuation = function.inlineContinuation, ref.isSuspend {
                let target = ref.suspendABI
                let masks = ref.suspendDefaultMasks == 0 ? 0 : ref.suspendDefaultMasks + 1
                let inputs = Array(arguments.dropLast(masks)) + [continuation] + (masks == 0 ? [] : Array(arguments.suffix(masks)))
                maxStack = max(maxStack, LeanMaxStackPlanner.requirement(base: 2, widths: inputs.map(\.type.width)))
                for argument in inputs { load(argument) }
                try inlineSuspendMarker(0)
                assembler.code.u1(0xB8); assembler.code.u2(try pool.member(target.ownerIsInterface ? 11 : 10, owner: target.owner ?? owner, name: target.name, descriptor: target.descriptor))
                try inlineSuspendMarker(1)
                if let result { try inlineSuspendResult(key: (ref.owner ?? owner) + "." + ref.name + ref.descriptor, physicalKey: (target.owner ?? owner) + "." + target.name + target.descriptor, result: result); store(result) }
                else { assembler.code.u1(0x57) }
                return
            }
            maxStack = max(maxStack, LeanMaxStackPlanner.requirement(base: 0, widths: arguments.map(\.type.width)))
            for argument in arguments { load(argument) }
            assembler.code.u1(0xB8)
            assembler.code.u2(try pool.member(ref.ownerIsInterface ? 11 : 10, owner: ref.owner ?? owner, name: ref.name, descriptor: ref.descriptor))
            if let result { try conversion(ref.result, result.type); store(result) }
            else if ref.result != .unit { assembler.code.u1(ref.result.width == 2 ? 0x58 : 0x57) }
        case let .invokeDynamic(name, descriptor, captures, samDescriptor, implementation, instantiatedDescriptor, result):
            maxStack = max(maxStack, max(1, LeanMaxStackPlanner.requirement(base: 0, widths: captures.map(\.type.width))))
            for capture in captures { load(capture) }
            let index = try pool.invokeDynamic(
                name: name,
                descriptor: descriptor,
                samDescriptor: samDescriptor,
                implementation: implementation,
                instantiatedDescriptor: instantiatedDescriptor
            )
            assembler.code.u1(0xBA); assembler.code.u2(index); assembler.code.u2(0)
            store(result)
        case let .abandonAllocations(objects):
            // Clear only this escaping edge. The other arm of an if still
            // owns the allocation until its invokespecial initializes it.
            for object in objects { assembler.code.u1(0x01); store(object) }
        case let .inlineDefaultLambdaConstruction(constructor, captures, destination):
            guard function.isInline, constructor.isConstructor, !constructor.isStatic, !constructor.isInterface,
                  constructor.result.referenceName == constructor.owner, !captures.isEmpty,
                  constructor.parameters == captures.map(\.type),
                  constructor.descriptor == "(" + captures.map(\.type.descriptor).joined() + ")V",
                  destination.type.referenceName != nil,
                  function.locals.prefix(function.parameterCount).contains(where: { $0.slot == destination.slot && $0.type == destination.type }),
                  !captures.contains(where: { $0.slot == destination.slot })
            else { throw JVMEmissionError.limit("Invalid JVM inline default lambda construction.") }
            // The Kotlin inliner extracts NEW/DUP/capture loads/<init> and
            // the parameter ASTORE together; no allocation scratch or
            // separate Class.forName belongs to this atomic region.
            try emitCanonicalConstruction(constructor.owner, receiver: destination, method: constructor, arguments: captures)
        case let .allocate(name, object):
            if function.isInline {
                // Exported inline bytecode must use NEW/DUP/ctor, without
                // uninitialized scratch locals. Preserve eager JVM class
                // initialization before evaluating the constructor arguments.
                inlineAllocations[object.slot] = name
                assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.string(name.replacingOccurrences(of: "/", with: "."))))
                assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: "java/lang/Class", name: "forName", descriptor: "(Ljava/lang/String;)Ljava/lang/Class;"))
                assembler.code.u1(0x57)
                return
            }
            uninitialized[object.slot] = assembler.code.data.count
            allocationOffsets[object.slot] = assembler.code.data.count
            assembler.code.u1(0xBB); assembler.code.u2(try pool.classInfo(name)); store(object)
        case let .initializeClass(name):
            // Force <clinit> before constructor arguments, matching kotlinc's
            // NEW-before-args initialization order. The allocation itself
            // still happens after the arguments are evaluated.
            assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.string(name.replacingOccurrences(of: "/", with: "."))))
            assembler.code.u1(0xB8); assembler.code.u2(try pool.member(10, owner: "java/lang/Class", name: "forName", descriptor: "(Ljava/lang/String;)Ljava/lang/Class;"))
            assembler.code.u1(0x57)
        case let .foreignCall(method, receiver, arguments, result):
            if let continuation = function.inlineContinuation, method.isSuspend {
                let target = method.suspendABI
                maxStack = max(maxStack, LeanMaxStackPlanner.requirement(base: receiver == nil ? 3 : 4, widths: arguments.map(\.type.width)))
                if let receiver { load(receiver) }
                for argument in arguments { load(argument) }; load(continuation)
                try inlineSuspendMarker(0)
                assembler.code.u1(target.isSpecial ? 0xB7 : (target.isStatic ? 0xB8 : (target.isInterface ? 0xB9 : 0xB6)))
                assembler.code.u2(try pool.member(target.isInterface ? 11 : 10, owner: target.owner, name: target.name, descriptor: target.descriptor))
                if target.isInterface && !target.isStatic && !target.isSpecial { assembler.code.u1(UInt8(target.parameters.reduce(1) { $0 + $1.width })); assembler.code.u1(0) }
                try inlineSuspendMarker(1)
                if let result { try inlineSuspendResult(key: method.owner + "." + method.name + method.descriptor, physicalKey: target.owner + "." + target.name + target.descriptor, result: result); store(result) }
                else { assembler.code.u1(0x57) }
                return
            }
            if function.isInline, method.isConstructor, let receiver, let name = inlineAllocations[receiver.slot] {
                try emitCanonicalConstruction(name, receiver: receiver, method: method, arguments: arguments)
                return
            }
            maxStack = max(maxStack, LeanMaxStackPlanner.requirement(base: method.isStatic ? 0 : 1, widths: arguments.map(\.type.width)))
            if let receiver { load(receiver) }
            for argument in arguments { load(argument) }
            assembler.code.u1(method.isConstructor || method.isSpecial ? 0xB7 : (method.isStatic ? 0xB8 : (method.isInterface ? 0xB9 : 0xB6)))
            assembler.code.u2(try pool.member(method.isInterface ? 11 : 10, owner: method.owner, name: method.name, descriptor: method.descriptor))
            if method.isInterface && !method.isStatic && !method.isSpecial {
                assembler.code.u1(UInt8(arguments.reduce(1, { $0 + $1.type.width }))); assembler.code.u1(0)
            }
            if method.isConstructor, let receiver { uninitialized.removeValue(forKey: receiver.slot) }
            if let result { try conversion(method.result, result.type); store(result) }
            else if !method.isConstructor && method.result != .unit { assembler.code.u1(method.result.width == 2 ? 0x58 : 0x57) }
        case let .getStatic(field, result):
            assembler.code.u1(0xB2); assembler.code.u2(try pool.member(9, owner: field.owner, name: field.name, descriptor: field.type.descriptor)); store(result)
        case let .putStatic(field, source):
            load(source); assembler.code.u1(0xB3); assembler.code.u2(try pool.member(9, owner: field.owner, name: field.name, descriptor: field.type.descriptor))
        case let .getField(field, object, result):
            load(object); assembler.code.u1(0xB4)
            assembler.code.u2(try pool.member(9, owner: field.owner, name: field.name, descriptor: field.type.descriptor)); store(result)
        case let .putField(field, object, source):
            load(object); load(source); assembler.code.u1(0xB5)
            assembler.code.u2(try pool.member(9, owner: field.owner, name: field.name, descriptor: field.type.descriptor))
        case let .newArray(element, count, result):
            load(count)
            let codes: [JVMValueType: UInt8] = [.boolean: 4, .char: 5, .float: 6, .double: 7, .byte: 8, .ubyte: 8, .short: 9, .ushort: 9, .int: 10, .uint: 10, .long: 11, .ulong: 11]
            if let code = codes[element] { assembler.code.u1(0xBC); assembler.code.u1(code) }
            else if let name = element.referenceName { assembler.code.u1(0xBD); assembler.code.u2(try pool.classInfo(name)) }
            else { throw JVMEmissionError.limit("Unsupported JVM array element.") }
            store(result)
        case let .arrayLength(array, result): load(array); assembler.code.u1(0xBE); store(result)
        case let .arrayGet(array, index, result):
            load(array); load(index)
            let element = try arrayElement(array.type)
            assembler.code.u1(arrayOpcode(element, store: false)); try conversion(element, result.type); store(result)
        case let .arraySet(array, index, source):
            load(array); load(index); load(source)
            let element = try arrayElement(array.type)
            try conversion(source.type, element); assembler.code.u1(arrayOpcode(element, store: true))
        case let .instanceOf(source, name, result):
            load(source); assembler.code.u1(0xC1); assembler.code.u2(try pool.classInfo(name)); store(result)
        case let .throwValue(source): load(source); assembler.code.u1(0xBF)
        case let .monitor(source, enter): load(source); assembler.code.u1(enter ? 0xC2 : 0xC3)
        case let .regionBoundary(label): assembler.labels[label] = assembler.code.data.count
        case let .exceptionHandler(label, exception, preserving):
            assembler.mark(label)
            let offset = assembler.code.data.count
            handlerStacks[offset] = exception.type.referenceName!
            let preservedSlots = Set(preserving.map(\.slot))
            preservedHandlerSlots[offset] = preservedSlots
            uninitialized = allocationOffsets.filter { preservedSlots.contains($0.key) }
            if function.isConstructor && preservedSlots.contains(0) { uninitialized[0] = -1 }
            frameUninitialized[offset] = uninitialized
            store(exception)
            // Allocation temporaries can be uninitialized on exceptional edges.
            // Handler frames merge them as TOP, then restore their fixed types.
            for instruction in function.instructions {
                if case let .allocate(_, object) = instruction, !preservedSlots.contains(object.slot) { assembler.code.u1(0x01); store(object) }
            }
        case let .print(argument, newline):
            assembler.code.u1(0xB2)
            assembler.code.u2(try pool.member(9, owner: "java/lang/System", name: "out", descriptor: "Ljava/io/PrintStream;"))
            // A non-null CharArray binds PrintStream.println(char[]), which
            // prints the characters; the Object overload would print the
            // [C@ identity string instead.
            let parameterType = argument.map { arg in
                arg.type.referenceName == "[C" && !arg.type.isNullable ? arg.type : arg.type.stringParameter
            }
            if let argument, let parameterType { load(argument); try conversion(argument.type, parameterType) }
            assembler.code.u1(0xB6)
            assembler.code.u2(try pool.member(10, owner: "java/io/PrintStream", name: newline ? "println" : "print", descriptor: "(" + (parameterType?.descriptor ?? "") + ")V"))
        case let .label(label): assembler.mark(label)
        case let .jump(label): assembler.jump(label)
        case let .jumpIfFalse(value, label): load(value); try assembler.branch(0x99, to: label)
        case let .defaultArgument(mask, bit, label):
            load(mask); assembler.code.u1(0x13); assembler.code.u2(try pool.constant(.int(bit))); assembler.code.u1(0x7E)
            if function.isInline { assembler.shortBranch(0x99, to: label) }
            else { try assembler.branch(0x99, to: label) }
        case let .returnValue(value):
            if function.inlineContinuation != nil {
                if let value { load(value); try conversion(value.type,  .reference("java/lang/Object", nullable: true)) }
                else { assembler.code.u1(0xB2); assembler.code.u2(try pool.member(9, owner: "kotlin/Unit", name: "INSTANCE", descriptor: "Lkotlin/Unit;")) }
                assembler.code.u1(0xB0)
                return
            }
            if let value {
                load(value)
                assembler.code.u1(0xAC + familyOffset(value.type))
            } else { assembler.code.u1(0xB1) }
        }
    }
    func binary(_ op: BinaryOp, _ left: JVMValue, _ right: JVMValue, _ result: JVMValue) throws {
        load(left)
        if left.type == .ubyte { try mask(255) }; if left.type == .ushort { try mask(65535) }
        load(right)
        if right.type == .ubyte { try mask(255) }; if right.type == .ushort { try mask(65535) }
        switch LeanJVMBinaryEmission.plan(op, left: left.type) {
        case .opcode(let opcode):
            assembler.code.u1(opcode)
            try narrow(result.type)
            store(result)
        case .unsignedDivision(let remainder):
            let owner = left.type == .uint ? "java/lang/Integer" : "java/lang/Long"
            try invoke(owner, remainder ? "remainderUnsigned" : "divideUnsigned",
                       "(" + left.type.descriptor + right.type.descriptor + ")" + left.type.descriptor)
            try narrow(result.type)
            store(result)
        case .referenceEquality(let negated):
            assembler.code.u1(0xB8)
            assembler.code.u2(try pool.member(10, owner: "java/util/Objects", name: "equals", descriptor: "(Ljava/lang/Object;Ljava/lang/Object;)Z"))
            if negated { assembler.code.u1(0x04); assembler.code.u1(0x82) }
            store(result)
        case .numericComparison(let branch, let prelude, let unsigned):
            if unsigned {
                let owner = left.type == .uint ? "java/lang/Integer" : "java/lang/Long"
                try invoke(owner, "compareUnsigned", "(" + left.type.descriptor + right.type.descriptor + ")I")
            }
            if let prelude { assembler.code.u1(prelude) }
            try comparison(branch, result)
        case .unsupported:
            throw JVMEmissionError.limit("Unsupported JVM comparison.")
        }
    }
    func comparison(_ opcode: UInt8, _ result: JVMValue) throws {
        let yes = assembler.freshLabel(), end = assembler.freshLabel()
        try assembler.branch(opcode, to: yes)
        assembler.code.u1(0x03); store(result); assembler.jump(end)
        assembler.mark(yes); assembler.code.u1(0x04); store(result); assembler.mark(end)
    }
    func stackMaps(codeSize: Int) throws -> Data? {
        guard !assembler.frames.isEmpty else { return nil }
        let pcs = assembler.frames.map(UInt64.init)
        guard let frames = LeanStackMapFramePlanner.frames(pcs) else {
            throw JVMEmissionError.limit("Lean JVM stack-map frame planner is unavailable.")
        }
        guard frames.count <= Int(UInt16.max) else { throw JVMEmissionError.limit("JVM stack-map frame count exceeds classfile capacity.") }
        var bytes = JVMBytes(); bytes.u2(UInt16(frames.count))
        let allocationSlots: Set<Int> = preservedHandlerSlots.isEmpty ? [] : Set(function.instructions.compactMap { instruction in
            if case let .allocate(_, object) = instruction { return object.slot }
            return nil
        })
        for (offset, delta) in frames {
            guard offset >= 0, offset < codeSize else { throw JVMEmissionError.limit("JVM stack-map frame is outside method code.") }
            guard delta >= 0, delta <= Int(UInt16.max) else { throw JVMEmissionError.limit("JVM stack-map frame delta exceeds classfile capacity.") }
            bytes.u1(255); bytes.u2(UInt16(delta))
            bytes.u2(UInt16(function.locals.count))
            let preservedSlots = preservedHandlerSlots[offset]
            for value in function.locals {
                if case .unit = value.type.stackType { throw JVMEmissionError.limit("Unit has no JVM local slot.") }
                let isHandlerSlot = preservedSlots.map { allocationSlots.contains(value.slot) && !$0.contains(value.slot) } ?? false
                let uninitialized = frameUninitialized[offset]?[value.slot]
                let stackKind: Int
                switch value.type.stackType {
                case .int, .boolean, .byte, .short, .char, .uint, .ulong, .ubyte, .ushort: stackKind = 0
                case .float: stackKind = 1
                case .double: stackKind = 2
                case .long: stackKind = 3
                case .string, .reference, .unsignedArray: stackKind = 4
                case .unit: fatalError("unreachable")
                }
                switch LeanVerificationTypePlanner.authoritativeTag(
                    isHandlerSlot: isHandlerSlot, uninitialized: uninitialized,
                    isThis: uninitialized == -1, stackKind: stackKind
                ) {
                case .top: bytes.u1(0)
                case .uninitializedThis: bytes.u1(6)
                case let .uninitializedAt(allocation): bytes.u1(8); bytes.u2(UInt16(allocation))
                case let .typed(tag):
                    bytes.u1(UInt8(tag))
                    if tag == 7 { bytes.u2(try pool.classInfo(value.type.referenceName!)) }
                }
            }
            if let exception = handlerStacks[offset] { bytes.u2(1); bytes.u1(7); bytes.u2(try pool.classInfo(exception)) }
            else { bytes.u2(0) }
        }
        return bytes.data
    }
}

extension JVMMethodEmitter {
    func arrayElement(_ type: JVMValueType) throws -> JVMValueType {
        switch LeanJVMArrayAccess.element(of: type) {
        case .element(let element): return element
        case .notArray: throw JVMEmissionError.limit("Expected JVM array.")
        case .unsupported: throw JVMEmissionError.limit("Unsupported array descriptor.")
        }
    }

    func arrayOpcode(_ type: JVMValueType, store: Bool) -> UInt8 {
        LeanJVMArrayAccess.opcode(for: type, store: store)
    }
}

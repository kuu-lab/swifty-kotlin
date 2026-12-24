import Foundation
#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

import CompilerCore

extension LLVMCAPIBindings {
    func defaultTargetTriple() -> String? {
        guard let triplePtr = getDefaultTargetTripleFn() else {
            return nil
        }
        defer { disposeMessageFn(triplePtr) }
        return String(cString: triplePtr)
    }

    func createTargetMachine(triple: String, optLevel: OptimizationLevel) -> LLVMTargetMachineRef? {
        precondition(Self.targetRegistryOwner.isPrepared(imageID: targetRegistryImageID),
                     "LLVM target registry must be prepared before target machine creation")
        var target: LLVMTargetRef?
        var errorMessage: UnsafeMutablePointer<CChar>?
        let status = triple.withCString { getTargetFromTripleFn($0, &target, &errorMessage) }
        if status != 0 {
            if let errorMessage {
                disposeMessageFn(errorMessage)
            }
            return nil
        }

        let opt = llvmOptLevel(optLevel)
        let reloc: UInt32 = 0
        let codeModel: UInt32 = 0
        return triple.withCString { tripleCStr in
            "generic".withCString { cpuCStr in
                "".withCString { featuresCStr in
                    createTargetMachineFn(target, tripleCStr, cpuCStr, featuresCStr, opt, reloc, codeModel)
                }
            }
        }
    }

    func disposeTargetMachine(_ machine: LLVMTargetMachineRef?) {
        disposeTargetMachineFn(machine)
    }

    func applyTargetMachine(_ machine: LLVMTargetMachineRef?, to module: LLVMModuleRef?) -> Bool {
        guard let machine, let module else {
            return false
        }
        guard let targetData = createTargetDataLayoutFn(machine) else {
            return false
        }
        defer { disposeTargetDataFn(targetData) }
        guard let layoutCString = copyStringRepOfTargetDataFn(targetData) else {
            return false
        }
        defer { disposeMessageFn(layoutCString) }
        setDataLayoutFn(module, layoutCString)
        return true
    }

    func emitObject(targetMachine: LLVMTargetMachineRef?, module: LLVMModuleRef?, outputPath: String) -> String? {
        guard let targetMachine, let module else {
            return "LLVM target machine is not initialized."
        }

        let mutablePath = strdup(outputPath)
        defer { free(mutablePath) }
        guard let mutablePath else {
            return "Unable to allocate output path buffer."
        }

        var errorMessage: UnsafeMutablePointer<CChar>?
        let status = emitToFileFn(targetMachine, module, mutablePath, 1, &errorMessage)
        if status == 0 {
            return nil
        }
        defer {
            if let errorMessage {
                disposeMessageFn(errorMessage)
            }
        }
        if let errorMessage {
            return String(cString: errorMessage)
        }
        return "LLVMTargetMachineEmitToFile failed."
    }

    /// All available target families are registered before a usable binding
    /// escapes the loader. Repeated target machine creation is registry-read
    /// only; a later request for another architecture must not register it
    /// while a worker is using the first architecture.
    func prepareTargetRegistry() {
        let owner = Self.targetRegistryOwner
        let imageID = targetRegistryImageID
        // Fast path for later sessions. On first load acquire the process
        // lock before the owner lock, in the same order as target machine
        // creation (which can already be inside the Linux process lock).
        guard !owner.isPrepared(imageID: imageID) else { return }
        CodegenCriticalSection.withLLVMTargetRegistrationLock {
            owner.prepare(imageID: imageID, retaining: self) {
                Self.registerAvailableTargetHooks([
                    [initializeX86TargetInfoFn, initializeX86TargetFn,
                     initializeX86TargetMCFn, initializeX86AsmPrinterFn],
                    [initializeAArch64TargetInfoFn, initializeAArch64TargetFn,
                     initializeAArch64TargetMCFn, initializeAArch64AsmPrinterFn],
                    [initializeWebAssemblyTargetInfoFn, initializeWebAssemblyTargetFn,
                     initializeWebAssemblyTargetMCFn, initializeWebAssemblyAsmPrinterFn],
                ], invoke: { $0() })
            }
        }
    }

    // Not every LLVM build includes every target family. A missing hook is
    // not a failed library load: target lookup still reports unsupported
    // triples as before. Present hooks retain their original order.
    static func registerAvailableTargetHooks<Hook>(_ families: [[Hook?]], invoke: (Hook) -> Void) {
        for family in families {
            for hook in family {
                if let hook { invoke(hook) }
            }
        }
    }

    static let targetRegistryOwner = LLVMTargetRegistryOwner()

    func llvmOptLevel(_ level: OptimizationLevel) -> UInt32 {
        switch level {
        case .O0:
            0
        case .O1:
            1
        case .O2:
            2
        case .O3:
            3
        }
    }
}

/// Retaining one successfully loaded binding keeps its dynamic-library image
/// alive for the process. A registration key therefore never outlives the
/// actual registry it describes. Failed binding/context probes never enter
/// this owner. Additional sessions keep their own binding and context state.
/// The lock protects the retained-image table and the once operation; the
/// registration callback is synchronous and never calls back into the owner.
final class LLVMTargetRegistryOwner: @unchecked Sendable {
    private let lock = NSLock()
    private var retainedImages: [UInt: AnyObject] = [:]

    func prepare(imageID: UInt, retaining image: AnyObject, register: () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard retainedImages[imageID] == nil else { return }
        register()
        retainedImages[imageID] = image
    }

    func isPrepared(imageID: UInt) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return retainedImages[imageID] != nil
    }
}

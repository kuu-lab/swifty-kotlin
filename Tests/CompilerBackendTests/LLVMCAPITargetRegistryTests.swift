@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct LLVMCAPITargetRegistryTests {
    private final class Image {}

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        func increment() {
            lock.lock()
            defer { lock.unlock() }
            count += 1
        }

        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return count
        }
    }

    @Test
    func concurrentRegistrationRetainsFirstImageAndRunsOncePerImage() {
        let owner = LLVMTargetRegistryOwner()
        let calls = Counter()
        let firstID: UInt = 1
        let secondID: UInt = 2
        weak var retained: Image?
        do {
            let first = Image()
            retained = first
            owner.prepare(imageID: firstID, retaining: first, register: calls.increment)
        }
        #expect(retained != nil)
        DispatchQueue.concurrentPerform(iterations: 32) { index in
            owner.prepare(
                imageID: index.isMultiple(of: 2) ? firstID : secondID,
                retaining: Image(), register: calls.increment
            )
        }
        #expect(calls.value == 2)
        #expect(owner.isPrepared(imageID: firstID))
        #expect(owner.isPrepared(imageID: secondID))
        #expect(!owner.isPrepared(imageID: 3))
    }

    @Test
    func optionalTargetHooksKeepOrderAndDoNotRequireEveryFamily() {
        var called: [String] = []
        LLVMCAPIBindings.registerAvailableTargetHooks([
            ["x86-info", "x86-target", nil, "x86-printer"],
            [nil, nil, nil, nil],
            ["wasm-info", nil, "wasm-mc", "wasm-printer"],
        ]) { called.append($0) }
        #expect(called == ["x86-info", "x86-target", "x86-printer", "wasm-info", "wasm-mc", "wasm-printer"])
    }

    @Test
    func usableCandidateOnlyCanBeRetainedForRegistration() throws {
        let owner = LLVMTargetRegistryOwner()
        let calls = Counter()
        weak var rejected: Image?
        let selected = try #require(LLVMCAPIBindings.firstUsable(
            candidates: ["missing", "broken", "good"],
            bind: { candidate -> Image? in
                if candidate == "missing" { return nil }
                let image = Image()
                if candidate == "broken" { rejected = image }
                return image
            },
            isUsable: { $0 !== rejected },
            prepare: { image in
                owner.prepare(imageID: 2, retaining: image, register: calls.increment)
            },
            diagnose: { _ in }
        ))
        #expect(rejected == nil)
        #expect(selected !== rejected)
        #expect(calls.value == 1)
        #expect(!owner.isPrepared(imageID: 1))
        #expect(owner.isPrepared(imageID: 2))
    }

    @Test
    func independentSessionsSharePreparedImageAcrossAvailableArchitectures() throws {
        // With this test selected in a fresh process these concurrent loads
        // contend for the first registration, before any target machine exists.
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            guard let binding = LLVMBackendSession().loadBindings() else {
                Issue.record("LLVM could not be loaded by an independent session")
                return
            }
            #expect(LLVMCAPIBindings.targetRegistryOwner.isPrepared(imageID: binding.targetRegistryImageID))
        }
        let first = try #require(LLVMBackendSession().loadBindings())
        let second = try #require(LLVMBackendSession().loadBindings())
        #expect(first !== second)
        #expect(first.targetRegistryImageID == second.targetRegistryImageID)
        #expect(LLVMCAPIBindings.targetRegistryOwner.isPrepared(imageID: first.targetRegistryImageID))
        let hostTriple = try #require(first.defaultTargetTriple())
        var triples = [hostTriple]
        if first.initializeX86TargetInfoFn != nil, first.initializeX86TargetFn != nil,
           first.initializeX86TargetMCFn != nil, first.initializeX86AsmPrinterFn != nil {
            triples.append("x86_64-unknown-linux-gnu")
        }
        if first.initializeAArch64TargetInfoFn != nil, first.initializeAArch64TargetFn != nil,
           first.initializeAArch64TargetMCFn != nil, first.initializeAArch64AsmPrinterFn != nil {
            triples.append("aarch64-unknown-linux-gnu")
        }
        if first.initializeWebAssemblyTargetInfoFn != nil, first.initializeWebAssemblyTargetFn != nil,
           first.initializeWebAssemblyTargetMCFn != nil, first.initializeWebAssemblyAsmPrinterFn != nil {
            triples.append("wasm32-unknown-wasi")
        }
        let targetTriples = Array(Set(triples)).sorted()
        let imageID = first.targetRegistryImageID
        CodegenCriticalSection.withLLVMTargetRegistrationLock {
            let invalid = first.createTargetMachine(triple: "not-a-target-unknown-unknown", optLevel: .O0)
            #expect(invalid == nil)
            if let invalid { first.disposeTargetMachine(invalid) }
        }
        DispatchQueue.concurrentPerform(iterations: 24) { index in
            do {
                let binding = try #require(LLVMBackendSession().loadBindings())
                #expect(binding.targetRegistryImageID == imageID)
                #expect(LLVMCAPIBindings.targetRegistryOwner.isPrepared(imageID: imageID))
                let triple = targetTriples[index % targetTriples.count]
                // Deliberately retain the existing broad serialization for
                // target-machine operations. This tests registration and
                // multiple sessions, not future unlocked codegen.
                try CodegenCriticalSection.withLLVMTargetRegistrationLock {
                    let machine = try #require(binding.createTargetMachine(triple: triple, optLevel: .O0), "\(triple)")
                    binding.disposeTargetMachine(machine)
                }
            } catch {
                Issue.record("Failed to construct target machine: \(error)")
            }
        }
    }
}

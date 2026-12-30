@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

@Suite
struct LLVMCAPIBindingsLoadingTests {
    private static func bind(withoutSymbols absent: Set<String>) -> Result<LLVMCAPIBindings, LLVMCAPIBindings.MissingRequiredSymbols> {
        let presentSymbol = UnsafeMutableRawPointer(bitPattern: 0x10)!
        return LLVMCAPIBindings.makeBindings(
            handle: UnsafeMutableRawPointer(bitPattern: 0x1)!,
            libraryPath: "/opt/llvm/lib/libLLVM.dylib",
            lookup: { absent.contains($0) ? nil : presentSymbol }
        )
    }

    @Test
    func linuxLLVMLockProfileIsOptInAndSharesRegistrationLock() throws {
        enum ProbeError: Error { case expected }
        let linux = TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux-gnu", osVersion: nil)
        let other = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let profile = LinuxLLVMProcessLockProfile()
        var evaluatedLabels = 0
        func label() -> String {
            evaluatedLabels += 1
            return "unused"
        }
        #expect(CodegenCriticalSection.withLinuxLLVMProcessLock(target: linux, label: label()) { 7 } == 7)
        #expect(CodegenCriticalSection.withLinuxLLVMProcessLock(target: other, profile: profile, label: label()) { 8 } == 8)
        #expect(evaluatedLabels == 0)
        #expect(profile.snapshot().samples.isEmpty)

        // The uninstrumented registration holder must block the instrumented
        // object operations on the very same process lock.
        let queue = DispatchQueue(label: "llvm-lock-profile-test", attributes: .concurrent)
        let group = DispatchGroup()
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        queue.async(group: group) {
            CodegenCriticalSection.withLLVMTargetRegistrationLock {
                entered.signal()
                _ = release.wait(timeout: .now() + 5)
            }
        }
        try #require(entered.wait(timeout: .now() + 5) == .success)
        for index in 0..<2 {
            queue.async(group: group) {
                CodegenCriticalSection.withLinuxLLVMProcessLock(
                    target: linux, profile: profile, label: "partition-\(index)"
                ) {}
            }
        }
        let deadline = DispatchTime.now() + 3
        while profile.snapshot().pending < 2, DispatchTime.now() < deadline {
            Thread.sleep(forTimeInterval: 0.001)
        }
        #expect(profile.snapshot().pending == 2)
        #expect(profile.snapshot().samples.isEmpty)
        release.signal()
        try #require(group.wait(timeout: .now() + 5) == .success)

        #expect(throws: ProbeError.self) {
            try CodegenCriticalSection.withLinuxLLVMProcessLock(
                target: linux, profile: profile, label: "throw"
            ) { throw ProbeError.expected }
        }
        #expect(CodegenCriticalSection.withLinuxLLVMProcessLock(target: linux) { 9 } == 9)
        let result = profile.snapshot()
        #expect(result.pending == 0)
        #expect(result.peak == 2)
        #expect(Set(result.samples.map(\.label)) == ["partition-0", "partition-1", "throw"])
        let ordered = result.samples.sorted { $0.acquired < $1.acquired }
        for sample in ordered {
            #expect(sample.waitStart <= sample.acquired)
            #expect(sample.acquired <= sample.released)
        }
        for (first, next) in zip(ordered, ordered.dropFirst()) {
            #expect(first.released <= next.acquired)
        }
    }

    @Test
    func missingRequiredSymbolsAreAllNamedInDeclarationOrder() {
        let result = Self.bind(withoutSymbols: [
            "LLVMTargetMachineEmitToFile",
            "LLVMContextCreate",
            "LLVMGetTargetFromTriple",
        ])

        guard case .failure(let missing) = result else {
            Issue.record("binding must fail when required symbols are absent")
            return
        }
        #expect(missing.names == [
            "LLVMContextCreate",
            "LLVMGetTargetFromTriple",
            "LLVMTargetMachineEmitToFile",
        ])
    }

    @Test
    func missingOptionalSymbolsAreNotReportedAsRequired() {
        let result = Self.bind(withoutSymbols: [
            "LLVMDisposeTargetData",
            "LLVMBuildCall2",
            "LLVMRunPasses",
            "LLVMCreateDIBuilder",
        ])

        guard case .failure(let missing) = result else {
            Issue.record("binding must fail when a required symbol is absent")
            return
        }
        #expect(missing.names == ["LLVMDisposeTargetData"])
    }

    @Test(arguments: ["LLVMWriteBitcodeToMemoryBuffer", "LLVMParseBitcodeInContext2", "LLVMDisposeMemoryBuffer"])
    func missingOptionalBitcodeSymbolDisablesOnlyMergedWorkers(symbol: String) throws {
        let actual = try #require(LLVMCAPIBindings.loadUsable())
        let handle = try #require(dlopen(actual.libraryPath, RTLD_NOW | RTLD_LOCAL))
        let filtered: LLVMCAPIBindings
        switch LLVMCAPIBindings.makeBindings(
            handle: handle, libraryPath: actual.libraryPath,
            lookup: { $0 == symbol ? nil : dlsym(handle, $0) }
        ) {
        case let .success(bindings): filtered = bindings // owns the handle
        case let .failure(error):
            dlclose(handle)
            throw error
        }
        let arena = KIRArena()
        let interner = StringInterner()
        let types = TypeSystem()
        let loc = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        for index in 0 ..< 2 {
            let name = interner.intern("fallback\(index)")
            _ = arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: Int32(index)), name: name, params: [], returnType: types.unitType,
                body: [.returnUnit], isSuspend: false, isInline: false,
                sourceRange: SourceRange(start: loc, end: loc)
            )))
        }
        let timer = PhaseTimer()
        let emitter = NativeEmitter(
            target: .hostDefault(), optLevel: .O2, debugInfo: false, bindings: filtered,
            module: KIRModule(files: [], arena: arena), interner: interner,
            typeSystem: types, parallelJobs: 2, phaseTimer: timer
        )
        #expect(!filtered.supportsBitcodeContextRemapping)
        #expect(!emitter.canEmitMergedFunctionBodiesInParallel(emittableCount: 2))
        // Object partitions do not merge contexts and therefore keep their
        // existing eligibility independent of the missing bitcode API.
        #expect(emitter.canEmitFunctionBodiesInParallel(emittableCount: 2) == (filtered.linkModules2Fn != nil))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".ll")
        defer { try? FileManager.default.removeItem(at: output) }
        timer.beginPhase("Codegen")
        try emitter.emitLLVMIR(outputPath: output.path)
        timer.endPhase()
        let phase = try #require(timer.phaseRecords.first)
        func names(_ rows: [PhaseTimer.PhaseRecord]) -> [String] {
            rows.flatMap { [$0.name] + names($0.subRecords) }
        }
        #expect(!names(phase.subRecords).contains("IR/partition merge"))
        let ir = try String(contentsOf: output, encoding: .utf8)
        #expect(ir.contains("fallback0"))
        #expect(ir.contains("fallback1"))
    }

    @Test
    func missingRequiredSymbolsDiagnosticNamesLibraryAndSymbols() {
        let message = LLVMCAPIBindings.missingRequiredSymbolsDiagnostic(
            libraryPath: "/usr/lib/llvm-14/lib/libLLVM.so",
            missing: ["LLVMGetTargetFromTriple", "LLVMTargetMachineEmitToFile"]
        )

        #expect(message == "kswiftc: skipping LLVM library candidate /usr/lib/llvm-14/lib/libLLVM.so: "
            + "missing required symbols: LLVMGetTargetFromTriple, LLVMTargetMachineEmitToFile\n")
    }
}

@Suite
struct LLVMCAPIBindingsUsableCandidateTests {
    private final class Recorder {
        var bound: [String] = []
        var smokeTested: [String] = []
        var diagnostics: [String] = []
    }

    private static func select(
        candidates: [String],
        unbindable: Set<String> = [],
        failingSmokeTest: Set<String>,
        recorder: Recorder
    ) -> String? {
        LLVMCAPIBindings.firstUsable(
            candidates: candidates,
            bind: { candidate -> String? in
                recorder.bound.append(candidate)
                return unbindable.contains(candidate) ? nil : candidate
            },
            isUsable: { candidate in
                recorder.smokeTested.append(candidate)
                return !failingSmokeTest.contains(candidate)
            },
            diagnose: { recorder.diagnostics.append($0) }
        )
    }

    @Test
    func smokeTestFailureFallsBackToNextCandidateAndNamesTheSkippedLibrary() {
        let recorder = Recorder()
        let selected = Self.select(
            candidates: ["/opt/broken/libLLVM.dylib", "/opt/good/libLLVM.dylib", "/opt/unused/libLLVM.dylib"],
            failingSmokeTest: ["/opt/broken/libLLVM.dylib"],
            recorder: recorder
        )

        #expect(selected == "/opt/good/libLLVM.dylib")
        #expect(recorder.bound == ["/opt/broken/libLLVM.dylib", "/opt/good/libLLVM.dylib"])
        #expect(recorder.diagnostics == [
            "kswiftc: skipping LLVM library candidate /opt/broken/libLLVM.dylib: LLVMContextCreate returned null\n",
        ])
    }

    @Test
    func everySmokeTestFailureIsReportedWhenNoCandidateIsUsable() {
        let recorder = Recorder()
        let selected = Self.select(
            candidates: ["/a/libLLVM.so", "/b/libLLVM.so", "/c/libLLVM.so"],
            unbindable: ["/b/libLLVM.so"],
            failingSmokeTest: ["/a/libLLVM.so", "/c/libLLVM.so"],
            recorder: recorder
        )

        #expect(selected == nil)
        #expect(recorder.smokeTested == ["/a/libLLVM.so", "/c/libLLVM.so"])
        #expect(recorder.diagnostics == [
            LLVMCAPIBindings.smokeTestFailedDiagnostic(libraryPath: "/a/libLLVM.so"),
            LLVMCAPIBindings.smokeTestFailedDiagnostic(libraryPath: "/c/libLLVM.so"),
        ])
    }

    @Test
    func unbindableCandidatesAreNotSmokeTestedOrReportedHere() {
        let recorder = Recorder()
        let selected = Self.select(
            candidates: ["/missing/libLLVM.so", "/ok/libLLVM.so"],
            unbindable: ["/missing/libLLVM.so"],
            failingSmokeTest: [],
            recorder: recorder
        )

        #expect(selected == "/ok/libLLVM.so")
        #expect(recorder.smokeTested == ["/ok/libLLVM.so"])
        #expect(recorder.diagnostics.isEmpty)
    }

    @Test
    func relativeOverrideIsRejectedWithDiagnostic() {
        let override = LLVMCAPIBindings.libraryOverride(environment: ["KSWIFTK_LLVM_DYLIB": "relative/dir/libLLVM.so"])

        #expect(override == .rejected(
            diagnostic: "kswiftc: skipping LLVM library candidate relative/dir/libLLVM.so from KSWIFTK_LLVM_DYLIB: path is not absolute\n"
        ))
    }

    @Test
    func missingOverrideIsRejectedWithDiagnostic() {
        let missing = "/tmp/does-not-exist-kswiftk-\(UUID().uuidString).dylib"
        let resolved = URL(fileURLWithPath: missing).standardized.path

        let override = LLVMCAPIBindings.libraryOverride(environment: ["KSWIFTK_LLVM_DYLIB": missing])

        #expect(override == .rejected(
            diagnostic: "kswiftc: skipping LLVM library candidate \(resolved) from KSWIFTK_LLVM_DYLIB: file does not exist\n"
        ))
    }

    @Test
    func unsetOrEmptyOverrideIsSilent() {
        #expect(LLVMCAPIBindings.libraryOverride(environment: [:]) == .unset)
        #expect(LLVMCAPIBindings.libraryOverride(environment: ["KSWIFTK_LLVM_DYLIB": ""]) == .unset)
    }

    @Test
    func existingAbsoluteOverrideIsAcceptedAndListedFirst() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".dylib")
        _ = FileManager.default.createFile(atPath: tempURL.path, contents: Data())
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let resolved = tempURL.standardized.path

        let environment = ["KSWIFTK_LLVM_DYLIB": tempURL.path]

        #expect(LLVMCAPIBindings.libraryOverride(environment: environment) == .accepted(path: resolved))
        #expect(LLVMCAPIBindings.candidateLibraryPaths(environment: environment).first == resolved)
    }

    @Test
    func loadUsableReportsRejectedOverride() {
        var diagnostics: [String] = []

        _ = LLVMCAPIBindings.loadUsable(
            environment: ["KSWIFTK_LLVM_DYLIB": "relative/libLLVM.so"],
            diagnose: { diagnostics.append($0) }
        )

        #expect(diagnostics.first
            == "kswiftc: skipping LLVM library candidate relative/libLLVM.so from KSWIFTK_LLVM_DYLIB: path is not absolute\n")
    }
}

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

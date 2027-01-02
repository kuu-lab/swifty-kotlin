@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

@Suite
struct NativeObjectInventoryTests {
    private typealias Inventory = NativeObjectInventory

    @Test
    func darwinPreservesLinkageAndPhysicalSpelling() throws {
        let path = "/tmp/tool: tests/part: x.o"
        let output = """
        \(path): 00000000000000d8 (__DATA,__data) non-external _local
        \(path): 0000000000000010 (__TEXT,__text) external _same
        \(path): 0000000000000010 (__TEXT,__text) external _alias
        \(path): 00000000000000d4 (__DATA,__data) weak external _weak
        \(path): 0000000000000004 (common) (alignment 2^2) external _common
        \(path):                  (undefined) external _needed
        \(path):                  (undefined) weak external _optional
        \(path):                  (indirect) external _forward (for _needed)
        \(path): 0000000000000001 (__TEXT,__text) private external _private

        """
        let parsed = try Inventory.parse(output, paths: [path], format: .darwin)
        let records = try #require(parsed[path])
        #expect(records.map(\.name) == [
            "_local", "_same", "_alias", "_weak", "_common", "_needed", "_optional", "_forward", "_private",
        ])
        #expect(records.map(\.linkage) == [
            .local, .strong, .strong, .weak, .common, .required, .optional, .strong, .strong,
        ])
    }

    @Test
    func elfCombinesOnlyVisibleDefinitionsAcrossPartitions() throws {
        let paths = ["/tmp/client: a.o", "/tmp/client: b.o"]
        let output = """
        \(paths[0]): entry U 0 0
        \(paths[0]): hidden U 0 0
        \(paths[0]): optional w 0 0
        \(paths[0]): optionalData v 0 0
        \(paths[0]): common C 4 4
        \(paths[0]): object V 4 4
        \(paths[0]): strong W 0 b
        \(paths[1]): entry W 0 b
        \(paths[1]): hidden d 8 4
        \(paths[1]): strong T 10 a9
        \(paths[1]): object C 4 4

        """
        let records = try Inventory.parse(output, paths: paths, format: .posix)
        let scan = Inventory(records: records)
        let summary = try scan.summary(of: paths)
        #expect(summary.required == [Data("hidden".utf8)])
        #expect(summary.definitions == [
            Data("common".utf8): .common, Data("object".utf8): .common,
            Data("strong".utf8): .strong, Data("entry".utf8): .weak,
        ])
        let reversed = try scan.summary(of: paths.reversed())
        #expect(summary.definitions == reversed.definitions)
        #expect(summary.required == reversed.required)
    }

    @Test
    func rejectsPartialAmbiguousOrUnsupportedOutput() {
        let path = "/tmp/a: b.o"
        for output in ["", "foreign.o: x T 1 2\n", "\(path): x T 1 2", "\(path): x T z 2\n", "\(path): x T 1 2\nextra\n"] {
            #expect(throws: Inventory.Unverified.invalidOutput) {
                try Inventory.parse(output, paths: [path], format: .posix)
            }
        }
        #expect(throws: Inventory.Unverified.invalidOutput) {
            try Inventory.parse("\(path): x T 1 2\n", paths: [path, "/other.o"], format: .posix)
        }
        #expect(throws: Inventory.Unverified.unsupportedSymbol) {
            try Inventory.parse("\(path): x ? 1 2\n", paths: [path], format: .posix)
        }
        #expect(throws: Inventory.Unverified.unsupportedSymbol) {
            try Inventory.parse("\(path): (undefined) unfamiliar external _x\n", paths: [path], format: .darwin)
        }
        #expect(throws: Inventory.Unverified.unsupportedTarget) {
            try Inventory.Format(target: .wasmWASI)
        }
    }

    @Test
    func batchesBoundSizeAndSeparateOverlappingFilePrefixes() throws {
        let paths = (0 ..< 65).map { "/tmp/part \($0).o" }
        #expect(try Inventory.batches(paths).map(\.count) == [64, 1])
        let prefix = "/" + String(repeating: "x", count: 8200)
        #expect(try Inventory.batches([prefix + "a", prefix + "b"]).map(\.count) == [1, 1])
        #expect(try Inventory.batches(["/tmp/a", "/tmp/a: b"]).map(\.count) == [1, 1])
        for paths in [["relative.o"], ["@input"], ["/tmp/a\nb"], ["/tmp/a", "/tmp/a"]] {
            #expect(throws: Inventory.Unverified.unsupportedObject) { try Inventory.batches(paths) }
        }
        #expect(throws: Inventory.Unverified.exceededLimit) {
            try Inventory.batches((0 ..< 1025).map { "/\($0)" })
        }
        #expect(Inventory.selectedTool(library: "/missing/libLLVM.dylib") == nil)
    }

    @Test
    func requiresOneExactVersionFromTheSelectedTool() {
        let banner = "llvm-nm, compatible with GNU nm\nDebian LLVM version 19.1.7\n"
        #expect(Inventory.matchesVersion(banner, expected: "19.1.7"))
        #expect(!Inventory.matchesVersion(banner, expected: "19.1.6"))
        #expect(!Inventory.matchesVersion(banner + banner, expected: "19.1.7"))
        #expect(!Inventory.matchesVersion("llvm-nm 19.1.7\n", expected: "19.1.7"))
    }

    @Test(.enabled(if: LLVMCAPIBindings.loadUsable().flatMap { Inventory.matchingTool(for: $0) } != nil))
    func scansActualMachOAndELFObjects() throws {
        let bindings = try #require(LLVMCAPIBindings.loadUsable())
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("inventory: " + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("input.c")
        try """
        int common;
        static int local = 1;
        __attribute__((weak)) int weakData = 1;
        extern int optional(void) __attribute__((weak));
        extern int required(void);
        int entry(void) { return local + weakData + common + required() + (optional ? optional() : 0); }
        #ifdef __APPLE__
        __asm__(".globl _other\\n_other = _entry");
        #else
        int other(void) __attribute__((alias("entry")));
        #endif
        """.write(to: source, atomically: true, encoding: .utf8)
        let clang = CommandRunner.resolveExecutable("clang", fallback: "/usr/bin/clang")
        for darwin in [true, false] {
            let triple = darwin ? "x86_64-apple-macosx12" : "x86_64-linux-gnu"
            let object = root.appendingPathComponent("part: \(triple).o")
            let target = TargetTriple(
                arch: "x86_64", vendor: darwin ? "apple" : "unknown",
                os: darwin ? "macosx" : "linux-gnu", osVersion: nil
            )
            _ = try CommandRunner.run(executable: clang, arguments: [
                "-target", triple, "-fcommon", "-c", source.path, "-o", object.path,
            ])
            let inventory = try Inventory.inspect([object.path], target: target, bindings: bindings)
            let symbols = try #require(inventory.records[object.path])
            let expected: [String: Inventory.Linkage] = [
                "common": .common, "local": .local, "weakData": .weak, "optional": .optional,
                "required": .required, "entry": .strong, "other": .strong,
            ]
            for (name, linkage) in expected {
                #expect(symbols.contains(Inventory.Symbol(name: (darwin ? "_" : "") + name, linkage: linkage)))
            }
            #expect(throws: Inventory.Unverified.unsupportedObject) {
                try Inventory.inspect([source.path], target: target, bindings: bindings)
            }
        }
    }
}

@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

@Suite
struct WorkerMemberOwnershipTests {
    @Test(arguments: [false, true])
    func callsBindToWorkerAndCompanionDeclarations(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
            @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class, kotlinx.cinterop.ExperimentalForeignApi::class)
            package sample
            import kotlin.native.concurrent.Worker as W
            import kotlin.native.concurrent.TransferMode

            fun W.execute(label: String, producer: () -> Int, job: (Int) -> Int): Int = job(producer())
            fun W.park(marker: String): String = marker
            fun W.Companion.start(extra: Int): Int = extra
            fun implicitStart() = W.start(name = "alias")
            fun explicitStart() = W.Companion.start(errorReporting = false)
            fun boundStart(c: W.Companion) = c.start()
            fun customStart() = W.Companion.start(7)
            fun customJob(w: W, seed: Int) = w.execute("local", { 1 }) { it + seed }
            fun customPark(w: W) = w.park("extension")
            fun queue(w: W) = w.processQueue()
            fun wait(w: W) = w.park(0L)
            fun delayed(w: W) = w.executeAfter {}
            fun job(w: W) = w.execute(TransferMode.SAFE, { 35 }) { it + 7 }
            fun terminate(w: W) = w.requestTermination()
            fun pointer(w: W) = W.Companion.fromCPointer(w.asCPointer())
            """,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let worker = "kotlin.native.concurrent.Worker"
        var targets = [
            "implicitStart": "\(worker).Companion.start",
            "explicitStart": "\(worker).Companion.start",
            "boundStart": "\(worker).Companion.start",
            "customStart": "sample.start",
            "customJob": "sample.execute",
            "customPark": "sample.park",
            "queue": "\(worker).processQueue",
            "wait": "\(worker).park",
            "delayed": "\(worker).executeAfter",
            "job": "\(worker).execute",
            "terminate": "\(worker).requestTermination",
            "pointer": "\(worker).Companion.fromCPointer",
        ]
        let file = try #require(ast.files.first { ctx.sourceManager.origin(of: $0.fileID) == .user })
        for decl in file.topLevelDecls {
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  case let .expr(expression, _) = function.body,
                  let target = targets.removeValue(forKey: ctx.interner.resolve(function.name))
            else { continue }
            let chosen = try #require(sema.bindings.callBinding(for: expression)?.chosenCallee, "\(target)")
            let expected = try #require(ctx.symbol(target), "\(target)")
            #expect(chosen == expected, "\(target)")
            guard target.hasPrefix(worker) else { continue }
            let owner = target.split(separator: ".").dropLast().joined(separator: ".")
            #expect(sema.symbols.parentSymbol(for: chosen) == ctx.symbol(owner))
            #expect(sema.symbols.isImportedStdlibSymbol(chosen) == useArtifact)
        }
        #expect(targets.isEmpty)
    }

    @Test(arguments: [false, true])
    func rejectsWrongOwnerPrivateBridgeAndInvalidArguments(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        _ = try semaContext(
            from: """
            @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
            import kotlin.native.concurrent.Worker
            import kotlin.native.concurrent.TransferMode

            fun invalid(worker: Worker, seed: Int) {
                worker.start()
                Worker.processQueue()
                worker.__kkWorkerPark(1L, false)
                worker.requestTermination(false, false)
                Worker.start(name = 7)
                worker.execute(TransferMode.SAFE, { 7 }) { it + seed }
            }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0024", containing: "'start'"),
                .error("KSWIFTK-SEMA-0024", containing: "'processQueue'"),
                .error("KSWIFTK-SEMA-0024", containing: "'__kkWorkerPark'"),
                .error("KSWIFTK-SEMA-0002"),
                .error("KSWIFTK-SEMA-0473"),
                .error("KSWIFTK-SEMA-0430"),
            ],
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}

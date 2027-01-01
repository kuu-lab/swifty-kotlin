@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testJobChildrenMemberDispatch(useArtifact: Bool) throws {
        let library = useArtifact ? try Self.buildStdlibArtifact() : nil
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.ChildJob
        import kotlinx.coroutines.Job
        import kotlinx.coroutines.ParentJob

        fun fromJob(job: Job): Sequence<Job> = job.children
        fun fromChild(job: ChildJob): Sequence<Job> = job.children
        fun fromParent(job: ParentJob): Sequence<Job> = job.children
        """, includeStdlib: !useArtifact, stdlibLibraryPath: library)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let name = ctx.interner.intern("children")
        #expect(sema.symbols.lookupAll(fqName: root + [name]).isEmpty)
        for owner in ["Job", "NonCancellable"] {
            let path = root + [ctx.interner.intern(owner)]
            let symbol = try #require(sema.symbols.lookupNominal(fqName: path))
            let property = try #require(sema.symbols.lookup(fqName: path + [name]))
            #expect(sema.symbols.parentSymbol(for: property) == symbol)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.extensionPropertyReceiverType(for: property) == nil)
        }
        let job = try #require(sema.symbols.lookupNominal(fqName: root + [ctx.interner.intern("Job")]))
        let jobID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: job, sema: sema, interner: ctx.interner)
        for function in ["fromJob", "fromChild", "fromParent"] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let slots = body.compactMap { instruction -> Int? in
                guard case let .virtualCall(_, name, _, args, _, _, _, dispatch) = instruction,
                      case let .itableDynamic(typeID, slot) = dispatch,
                      name == ctx.interner.intern("get"), args.isEmpty, typeID == jobID
                else { return nil }
                return slot
            }
            // Raw job and task handles supply this slot through runtimeJobInterfaceMethod.
            #expect(slots == [13])
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func testJobChildrenOnSourceAndRawJobs(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "job_children.kt",
            moduleName: "JobChildren",
            expected: String(repeating: "true\n", count: 14),
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }
}

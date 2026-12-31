@testable import Runtime
import Testing

@Suite(.runtimeIsolation(.all))
struct RuntimeThreadPoolExecutorTests {
    private typealias Call0 = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
    private typealias Call1 = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int

    @Test func checkedITableOperationsKeepStateAndFailureBehavior() throws {
        var thrown = 123
        let name = runtimeMakeStringRaw("idle-test-pool")
        let pool = __kk_coroutine_new_thread_pool_executor(1, name, 0, &thrown)
        #expect(thrown == 0)
        try #require(pool != 0 && pool != runtimeNullSentinelInt)

        func method0(_ interfaceSlot: Int, _ methodSlot: Int) throws -> Call0 {
            let pointer = kk_itable_lookup(pool, interfaceSlot, methodSlot)
            try #require(pointer != 0)
            return unsafeBitCast(pointer, to: Call0.self)
        }
        let shutdown = try method0(0, 0)
        let shutdownNow = try method0(0, 1)
        let isShutdown = try method0(0, 2)
        let isTerminated = try method0(0, 3)
        let close = try method0(2, 0)
        let executePointer = kk_itable_lookup(pool, 1, 0)
        try #require(executePointer != 0)
        let execute = unsafeBitCast(executePointer, to: Call1.self)
        let wrong = registerRuntimeObject(RuntimeIntBox(42))

        // Invoke the actual registered functions with invalid receivers rather
        // than forging an address or starting an unsafe task.
        for invalid in [0, runtimeNullSentinelInt, wrong] {
            for call in [shutdown, shutdownNow, isShutdown, isTerminated, close] {
                thrown = 123
                #expect(call(invalid, &thrown) == 0)
                #expect(thrown != 0 && thrown != 123)
                #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Invalid thread pool Executor")
                #expect(call(invalid, nil) == 0)
            }
            thrown = 123
            #expect(execute(invalid, 0, &thrown) == 0)
            #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Invalid thread pool Executor")
            #expect(execute(invalid, 0, nil) == 0)
        }

        // No work is ever submitted to the live pool; execute is only called
        // after shutdown where the existing guard rejects it before pinning.
        thrown = 123
        #expect(isShutdown(pool, &thrown) == 0)
        #expect(thrown == 0)
        #expect(isTerminated(pool, &thrown) == 0)
        #expect(shutdown(pool, &thrown) == 0)
        #expect(thrown == 0)
        #expect(isShutdown(pool, &thrown) == 1)
        #expect(isTerminated(pool, &thrown) == 1)
        #expect(execute(pool, 0, &thrown) == 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Executor is shut down")
        let unused = shutdownNow(pool, &thrown)
        #expect(thrown == 0)
        #expect(kk_list_size(unused) == 0)
        #expect(close(pool, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test func dispatcherBridgeFactoriesKeepCheckedReturnAndErrorDefaults() throws {
        var thrown = 123
        let name = runtimeMakeStringRaw("checked-pool")
        #expect(__kk_coroutine_new_thread_pool_executor(0, name, 0, &thrown) == 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Expected at least one thread, but got 0")
        #expect(__kk_coroutine_new_thread_pool_executor(0, name, 0, nil) == 0)
        thrown = 123
        #expect(__kk_coroutine_new_thread_pool_executor(1, 0, 0, &thrown) == 0)
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Thread pool name is null")
        #expect(__kk_coroutine_new_thread_pool_executor(1, 0, 0, nil) == 0)

        for checked in [false, true] {
            thrown = 123
            let handle = checked
                ? __kk_dispatcher_as_executor(kk_dispatcher_default(), &thrown)
                : __kk_dispatcher_as_executor(kk_dispatcher_default(), nil)
            try #require(handle != 0)
            defer { _ = runtimeReleaseObject(handle) }
            #expect(thrown == (checked ? 0 : 123))
            let typeID = runtimeStableNominalTypeID(fqName: "java.util.concurrent.Executor")
            #expect(kk_itable_lookup_dynamic(handle, Int(typeID), 0) != 0)
        }
    }
}

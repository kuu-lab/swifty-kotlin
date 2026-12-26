import Foundation
@testable import Runtime
import Testing

private final class AutoCloseableFactoryTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var closeCount = 0
    private var lastClosureRaw = 0

    func reset() {
        lock.lock()
        closeCount = 0
        lastClosureRaw = 0
        lock.unlock()
    }

    func recordClose(closureRaw: Int) {
        lock.lock()
        closeCount += 1
        lastClosureRaw = closureRaw
        lock.unlock()
    }

    func snapshot() -> (count: Int, closureRaw: Int) {
        lock.lock()
        defer { lock.unlock() }
        return (closeCount, lastClosureRaw)
    }
}

private let autoCloseableFactoryState = AutoCloseableFactoryTestState()
private let autoCloseableCloseMessage = "factory close failure"

private let autoCloseableCloseAction: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { closureRaw, _ in
    autoCloseableFactoryState.recordClose(closureRaw: closureRaw)
    return 0
}

private let autoCloseableThrowingCloseAction: @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int = { _, outThrown in
    outThrown?.pointee = runtimeAllocateThrowable(message: autoCloseableCloseMessage)
    return runtimeExceptionCaughtSentinel
}

private func autoCloseableThrowableBox(from handle: Int) -> RuntimeThrowableBox? {
    guard handle != 0,
          handle != runtimeNullSentinelInt,
          let ptr = UnsafeMutableRawPointer(bitPattern: handle)
    else {
        return nil
    }
    return tryCast(ptr, to: RuntimeThrowableBox.self)
}

private func resetAutoCloseableFactoryTestState() {
    autoCloseableFactoryState.reset()
}

@Suite(.runtimeIsolation(.gcAndMetadata, resetAdditionalState: resetAutoCloseableFactoryTestState))
struct RuntimeAutoCloseableFactoryTests {
    @Test func factoryRegistersCloseMethod() {
        let resourceRaw = kk_auto_closeable_create(
            unsafeBitCast(autoCloseableCloseAction, to: Int.self),
            41
        )
        let closeFnPtr = kk_itable_lookup(resourceRaw, 0, 0)
        #expect(closeFnPtr != 0)

        let closeFn = unsafeBitCast(closeFnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var outThrown = 0
        let result = closeFn(resourceRaw, &outThrown)

        #expect(result == 0)
        #expect(outThrown == 0)
        let snapshot = autoCloseableFactoryState.snapshot()
        #expect(snapshot.count == 1)
        #expect(snapshot.closureRaw == 41)
    }

    /// KSP-721: `close()` written against an `AutoCloseable`-typed value dispatches through
    /// kk_itable_lookup_dynamic, so the factory must also register the interface itself.
    @Test func factoryRegistersAutoCloseableInterfaceForDynamicDispatch() {
        let resourceRaw = kk_auto_closeable_create(
            unsafeBitCast(autoCloseableCloseAction, to: Int.self),
            77
        )
        let autoCloseableTypeID = Int(runtimeStableNominalTypeID(fqName: "kotlin.AutoCloseable"))
        let closeFnPtr = kk_itable_lookup_dynamic(resourceRaw, autoCloseableTypeID, 0)
        #expect(closeFnPtr != 0)

        let closeFn = unsafeBitCast(closeFnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var outThrown = 0
        let result = closeFn(resourceRaw, &outThrown)

        #expect(result == 0)
        #expect(outThrown == 0)
        let snapshot = autoCloseableFactoryState.snapshot()
        #expect(snapshot.count == 1)
        #expect(snapshot.closureRaw == 77)
    }

    @Test func factoryNominalAliasesAndRepeatedCloseDispatch() {
        let fn = unsafeBitCast(autoCloseableCloseAction, to: Int.self)
        let auto = kk_auto_closeable_create(fn, 51)
        let closeable = kk_closeable_create(fn, 52)
        let autoNames = ["kotlin.AutoCloseable", "java.lang.AutoCloseable"]
        let closeNames = ["kotlin.io.Closeable", "java.io.Closeable"]
        for name in autoNames + closeNames {
            let id = runtimeStableNominalTypeID(fqName: name)
            let token = Int((id << RuntimeTypeTokenEncoding.payloadShift) | RuntimeTypeTokenEncoding.nominalBase)
            #expect(kk_op_is(closeable, token) == 1)
            #expect(kk_op_is(auto, token) == (autoNames.contains(name) ? 1 : 0))
            let entry = kk_itable_lookup_dynamic(closeable, Int(id), 0)
            #expect(entry != 0)
            if entry != 0 {
                let close = unsafeBitCast(entry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
                var thrown = 0
                #expect(close(closeable, &thrown) == 0)
                #expect(thrown == 0)
            }
        }
        #expect(autoCloseableFactoryState.snapshot().count == 4)
        #expect(autoCloseableFactoryState.snapshot().closureRaw == 52)
        for name in autoNames {
            let id = runtimeStableNominalTypeID(fqName: name)
            let entry = kk_itable_lookup_dynamic(auto, Int(id), 0)
            #expect(entry != 0)
            if entry != 0 {
                let close = unsafeBitCast(entry, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
                var thrown = 0
                #expect(close(auto, &thrown) == 0)
                #expect(thrown == 0)
            }
        }
        #expect(autoCloseableFactoryState.snapshot().count == 6)
        #expect(autoCloseableFactoryState.snapshot().closureRaw == 51)
    }

    @Test func factoryClosePropagatesCloseException() {
        let resourceRaw = kk_auto_closeable_create(
            unsafeBitCast(autoCloseableThrowingCloseAction, to: Int.self),
            0
        )
        let closeFnPtr = kk_itable_lookup(resourceRaw, 0, 0)
        #expect(closeFnPtr != 0)

        let closeFn = unsafeBitCast(closeFnPtr, to: (@convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int).self)
        var outThrown = 0
        let result = closeFn(resourceRaw, &outThrown)

        #expect(result == runtimeExceptionCaughtSentinel)
        #expect(autoCloseableThrowableBox(from: outThrown)?.message == autoCloseableCloseMessage)
    }
}

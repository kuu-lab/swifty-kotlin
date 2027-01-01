/// Slots in the existing Native synchronization interfaces used by runtime
/// bridges. The bundled declaration layout tests check these ABI constants.
public enum RuntimeSynchronizationInterfaceSlots {
    public enum Mutex {
        public static let lockOwner = 1
        public static let unlockOwner = 3
    }

    public enum Semaphore {
        public static let acquire = 0
        public static let release = 1
        public static let tryAcquire = 2
        public static let availablePermits = 3
    }
}

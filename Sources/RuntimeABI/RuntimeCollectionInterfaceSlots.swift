/// Stable slots used by the runtime source collection interface bridges.
/// Compiler layout tests compare these values against actual bundled declarations.
/// Changing a slot is an ABI change; keep it synchronized with layout.
public enum RuntimeCollectionInterfaceSlots {
    public enum Collection {
        public static let size = 4
        public static let isEmpty = 0
        public static let contains = 1
    }

    public enum Set {
        public static let size = 3
    }

    public enum List {
        public static let get = 0
        public static let listIteratorAt = 1
        public static let subList = 2
        public static let listIterator = 5
        public static let indexOf = 6
        public static let lastIndexOf = 7
    }

    public enum MutableList {
        public static let subList = 0
        public static let set = 1
    }

    public enum MutableCollection {
        public static let add = 0
    }

    public enum MutableSet {
        public static let add = 0
    }

    public enum Map {
        public static let entries = 4
        public static let keys = 5
        public static let size = 6
        public static let values = 7
        public static let isEmpty = 0
        public static let get = 1
        public static let containsKey = 2
        public static let containsValue = 3
    }

    public enum MutableMap {
        public static let put = 0
        public static let putAll = 1
        public static let remove = 2
        public static let clear = 3
    }

    public enum MapEntry {
        public static let key = 0
        public static let value = 1
    }
}

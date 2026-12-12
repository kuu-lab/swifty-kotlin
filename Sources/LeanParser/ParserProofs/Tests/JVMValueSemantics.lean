import ParserProofs.JVMCodegenPlans
import ParserProofs.Runtime.JVMCodegenPlansRuntime

set_option warningAsError true

namespace ParserProofs.JVMValueSemantics.Tests

open ParserProofs.JVMValueSemantics

#guard methodOrder.map rank = [0, 1, 2]
#guard (decide .equals false .int false).generate = true
#guard (decide .equals true .int false).generate = false
#guard (decide .hashCode false .float false).order = 1
#guard (decide .toString false .float false).order = 2
#guard equalityPolicy .float = .floatCompare
#guard equalityPolicy .double = .doubleCompare
#guard equalityPolicy .int = .direct
#guard hashPolicy .primitiveArray = .primitiveArray
#guard hashPolicy .objectArray = .objectArray
#guard hashPolicy .uint = .primitiveUnsigned
#guard hashPolicy .long = .primitiveSigned
#guard hashPolicy .string = .objects
#guard renderPolicy .primitiveArray false = .primitiveArray
#guard renderPolicy .objectArray false = .objectArray
#guard renderPolicy .primitiveArray true = .appendObject
#guard renderPolicy .objectArray true = .appendObject
#guard renderPolicy .byte false = .appendInt
#guard renderPolicy .short false = .appendInt
#guard renderPolicy .uint false = .appendObject
#guard renderPolicy .string false = .appendString
#guard renderPolicy .reference false = .appendObject

open ParserProofs.Runtime.JVMValueSemantics

#guard (run ⟨0, 0, 2, 0⟩).generate = 1
#guard (run ⟨0, 1, 2, 0⟩).generate = 0
#guard (run ⟨0, 0, 2, 0⟩).signature = 252
#guard (run ⟨1, 0, 2, 0⟩).signature = 65
#guard (run ⟨2, 0, 2, 0⟩).signature = 66
#guard (run ⟨0, 0, 4, 0⟩).policy = 2
#guard (run ⟨0, 0, 5, 0⟩).policy = 3
#guard (run ⟨1, 0, 14, 1⟩).policy = 1
#guard (run ⟨2, 0, 14, 1⟩).policy = 10
#guard (run ⟨1, 0, 15, 0⟩).policy = 2
#guard (run ⟨2, 0, 15, 0⟩).policy = 2
#guard (run ⟨1, 0, 9, 0⟩).policy = 4
#guard (run ⟨2, 0, 9, 0⟩).policy = 10
#guard (run ⟨2, 0, 6, 0⟩).policy = 4
#guard (run ⟨2, 0, 13, 0⟩).policy = 9

end ParserProofs.JVMValueSemantics.Tests

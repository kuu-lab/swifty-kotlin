@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct IndexedCompoundArrayIdentityTests {
    @Test
    func starProjectedUserArrayUsesItsIndependentGetAndSet() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Array<T>(var value: Int) {
            operator fun get(index: Int): Int = value + index
            operator fun set(index: Int, next: Int) { value = next - index }
        }
        fun add(a: Array<*>): Int { a[1] += 2; return a[1] }
        fun times(a: Array<*>): Int { a[1] *= 2; return a[1] }
        class Element(val value: Int) {
            operator fun plus(delta: Int) = Element(value + delta)
        }
        class Holder(var element: Element) {
            operator fun get(index: Int) = element
            operator fun set(index: Int, next: Element) { element = next }
        }
        fun custom(holder: Holder): Element { holder[0] += 2; return holder[0] }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let assignments = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case .indexedCompoundAssign = ast.arena.exprs[index] else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(assignments.count == 3)
        var arrays = 0
        var custom = 0
        for assignment in assignments {
            let get = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
            let set = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: assignment)?.setCall.chosenCallee)
            if sema.symbols.symbol(get)?.fqName == ["shadows", "Array", "get"].map(ctx.interner.intern) {
                #expect(sema.symbols.symbol(set)?.fqName == ["shadows", "Array", "set"].map(ctx.interner.intern))
                arrays += 1
            } else {
                #expect(sema.symbols.symbol(get)?.fqName == ["shadows", "Holder", "get"].map(ctx.interner.intern))
                #expect(sema.symbols.symbol(set)?.fqName == ["shadows", "Holder", "set"].map(ctx.interner.intern))
                let operation = try #require(sema.bindings.indexedCompoundAssignElementOperatorBinding(for: assignment))
                #expect(operation.kind == .binary)
                #expect(operation.call.parameterMapping == [0: 0])
                #expect(sema.symbols.symbol(operation.call.chosenCallee)?.fqName == ["shadows", "Element", "plus"].map(ctx.interner.intern))
                let signature = try #require(sema.symbols.functionSignature(for: operation.call.chosenCallee))
                #expect(signature.returnType == operation.resultType)
                custom += 1
            }
        }
        #expect(arrays == 2)
        #expect(custom == 1)
    }

    @Test
    func canonicalStarProjectedArrayStillRejectsCompoundWrite() throws {
        _ = try semaContext(from: """
        fun invalid(a: Array<*>) { a[0] += 2 }
        """, expecting: [.error("KSWIFTK-SEMA-STAR-PROJECTED-WRITE", containing: "star-projected array")],
            includeStdlib: false)
    }
}

@Suite
struct IndexedNumericArrayIncrementTests {
    @Test
    func genericIndexedGetSetAcceptsNumericIncrementAndDecrement() throws {
        let ctx = try semaContext(from: """
        class A<T>(var value: T) {
            operator fun get(i: Int) = value
            operator fun set(i: Int, newValue: T) { value = newValue }
        }
        fun updateIndexedNumbers() {
            val aByte = A<Byte>(1)
            val aShort = A<Short>(1)
            val aInt = A<Int>(1)
            val aLong = A<Long>(1)
            val aFloat = A<Float>(1.0f)
            val aDouble = A<Double>(1.0)

            aByte[0]++
            aByte[0]--
            aShort[0]++
            aShort[0]--
            aInt[0]++
            aInt[0]--
            aLong[0]++
            aLong[0]--
            aFloat[0]++
            aFloat[0]--
            aDouble[0]++
            aDouble[0]--
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func indexedLongAndDoubleCompoundAssignmentsAcceptIntLiterals() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val longs = mutableListOf(0L, 0L, 0L)
            longs[1] += 5
            val doubles = mutableListOf(0.0, 0.0)
            doubles[1] += 5
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitIndexedCompoundAssignmentStillChecksRightHandType() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val values = byteArrayOf(1)
            values[0] += 1L
        }
        """, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test
    func indexedSmallIntegerArrayIncrementAndDecrementTypecheck() throws {
        let ctx = try semaContext(from: """
        @OptIn(ExperimentalUnsignedTypes::class)
        fun main() {
            val bytes = byteArrayOf(127, -128)
            bytes[0]++
            bytes[1]--
            val shorts = shortArrayOf(32767, -32768)
            shorts[0]++
            shorts[1]--
            val ubytes = ubyteArrayOf(255u, 0u)
            ubytes[0]++
            ubytes[1]--
            val ushorts = ushortArrayOf(65535u, 0u)
            ushorts[0]++
            ushorts[1]--
        }
        """, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

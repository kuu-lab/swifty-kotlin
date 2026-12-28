@testable import CompilerCore
import Testing

struct JVMMetadataFlagsScalarTests {
    @Test func methodAccessPresenceAndConstructorMask() throws {
        func method(_ access: UInt16?, constructor: Bool = false) throws -> Int {
            try #require(LeanJVMMetadataFlags.method(
                access: access,
                isPrivate: false,
                isInternal: false,
                isAbstract: false,
                hasAnnotations: false,
                isOperator: true,
                isInfix: true,
                isInline: true,
                isSuspend: true,
                isConstructor: constructor,
                isSecondary: true,
                isCustomAccessor: true,
                isInlineAccessor: true
            ))
        }
        let modifiers = 256 | 512 | 1024 | 8192 | 64
        #expect(try method(nil) == (6 | modifiers))
        #expect(try method(0) == (6 | 16 | modifiers))
        #expect(try method(0x0014) == (4 | modifiers))
        #expect(try method(0x0014, constructor: true) == (4 | 16))
    }

    @Test func propertyConstAndVisibilityPrecedence() throws {
        let flags = try #require(LeanJVMMetadataFlags.property(
            getterAccess: 0x0010,
            isPrivate: true,
            isProtected: true,
            isInternal: true,
            isGetterAbstract: true,
            isConst: true,
            hasAnnotationsMethod: true,
            hasSetter: true,
            isLateinit: true,
            hasDelegate: true,
            isMovedFromInterfaceCompanion: true
        ))
        #expect(flags.flags == (2 | 2048 | 8192 | 1 | 512 | 256 | 1024 | 4096 | 32768))
        #expect(flags.jvmFlags == 1)
        let ordinary = try #require(LeanJVMMetadataFlags.property(
            getterAccess: 0,
            isPrivate: false,
            isProtected: false,
            isInternal: false,
            isGetterAbstract: true,
            isConst: false,
            hasAnnotationsMethod: false,
            hasSetter: false,
            isLateinit: false,
            hasDelegate: false,
            isMovedFromInterfaceCompanion: false
        ))
        #expect(ordinary.flags == (6 | 32 | 512))
        #expect(ordinary.jvmFlags == 0)
    }

    @Test func classKindAndSealedPrecedence() throws {
        let flags = try #require(LeanJVMMetadataFlags.classDeclaration(
            access: 0x0400,
            isPrivate: false,
            isProtected: true,
            isInternal: false,
            isSealed: true,
            isInterface: true,
            hasAnnotations: true,
            isValue: true,
            isFunInterface: true,
            isData: true,
            isInner: true,
            isCompanion: true,
            isObject: true,
            isEnum: true,
            isAnnotation: true
        ))
        #expect(flags.flags == (4 | 48 | 384 | 1 | 8192 | 16384 | 1024 | 512))
        #expect(flags.jvmFlags == 1)
        let plain = try #require(LeanJVMMetadataFlags.classDeclaration(
            access: 0x0010,
            isPrivate: false,
            isProtected: false,
            isInternal: false,
            isSealed: false,
            isInterface: false,
            hasAnnotations: false,
            isValue: false,
            isFunInterface: false,
            isData: false,
            isInner: false,
            isCompanion: false,
            isObject: false,
            isEnum: false,
            isAnnotation: false
        ))
        #expect(plain.flags == 6)
        #expect(plain.jvmFlags == 0)
    }

    @Test func typeAliasFactOrderAndVisibility() throws {
        for mask in 0 ..< 16 {
            let facts = (0 ..< 4).map { mask & (1 << $0) != 0 }
            var trace: [Int] = []
            func fact(_ index: Int) -> Bool {
                trace.append(index)
                return facts[index]
            }
            let flags = try #require(LeanJVMMetadataFlags.typeAlias(
                isPrivate: fact(0),
                isProtected: fact(1),
                isInternal: fact(2),
                hasAnnotations: fact(3)
            ))
            #expect(trace == [0, 1, 2, 3])
            let visibility = facts[0] ? 2 : facts[1] ? 4 : facts[2] ? 0 : 6
            #expect(flags == (visibility | (facts[3] ? 1 : 0)))
        }
    }
}

import ParserProofs.PhysicalTypeLowering

namespace ParserProofs.Tests.PhysicalTypeLowering

#guard physicalRepr true == .stringStructAggregate
#guard physicalRepr false == .int64Scalar
#guard usesIntegerZero true == false
#guard usesIntegerZero false == true
#guard fieldIndex .data == 0
#guard fieldIndex .length == 1
#guard fieldIndex .byteCount == 2
#guard fieldIndex .hash == 3
#guard fieldIsPointer .data == true
#guard fieldIsPointer .length == false
#guard fieldWidthBits .hash == 64
#guard stringFieldCount == 4

end ParserProofs.Tests.PhysicalTypeLowering

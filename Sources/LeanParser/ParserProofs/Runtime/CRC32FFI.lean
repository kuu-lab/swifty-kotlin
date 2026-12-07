import ParserProofs.CRC32

namespace ParserProofs.Runtime.CRC32FFI

@[extern "kswiftk_lean_crc32_read_byte"]
opaque readByte (context : USize) (index : USize) : UInt8

@[export kswiftk_lean_crc32_resume]
def resume (context count : USize) (checksum : UInt32) : UInt32 :=
  crc32ResumeFrom (fun index => readByte context index.toUSize) count.toNat checksum

end ParserProofs.Runtime.CRC32FFI

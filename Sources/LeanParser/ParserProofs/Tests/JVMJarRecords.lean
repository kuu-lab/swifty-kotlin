import ParserProofs.Runtime.JVMConstantToRaw

namespace ParserProofs.Tests.JVMJarRecords

open ParserProofs.JVMJarRecords
open ParserProofs.Runtime.JVMJarRecords (run)

example : endRecord 0 0 0 =
    [0x50, 0x4b, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] := by decide

example : (layoutFrom 0 0 [] [⟨1, 5, 3⟩, ⟨2, 0, 9⟩]).placements =
    [(⟨1, 5, 3⟩, 0), (⟨2, 0, 9⟩, 38)] := by decide

example : (run ⟨#[0xffffffff, 0xffffffff - 30 - 0xffff, 0xffff]⟩).fits = true := by decide +kernel
example : (run ⟨#[0xffffffff, 0xffffffff - 30 - 0xffff + 1, 0xffff]⟩).fits = false := by decide +kernel
example : (run ⟨#[0, 0x100000000, 0]⟩).fits = false := by decide +kernel
example : (run ⟨#[0, 0, 0x10000]⟩).fits = false := by decide +kernel

end ParserProofs.Tests.JVMJarRecords

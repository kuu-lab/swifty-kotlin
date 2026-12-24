import ParserProofs.StringTemplateLexing

namespace ParserProofs

private def events (bytes : Array UInt8) (classify : UInt8 → UInt32 := UInt8.toUInt32) : List SBEvent :=
  sbScanBody (fun i => bytes[i]!) (fun i => classify bytes[i]!) bytes.size

example : events #[0x61, 0x22] = [(0, 0, 1), (1, 1, 2)] := by decide +kernel
example : events #[0x5C, 0x22, 0x22] = [(2, 0, 2), (0, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x61, 0x0A, 0x62, 0x22] = [(4, 1, 2), (0, 0, 3), (1, 3, 4)] := by decide +kernel
example : events #[0x61, 0x62] = [(0, 0, 2), (7, 2, 2)] := by decide +kernel
example : events #[] = [(7, 0, 0)] := by decide +kernel
example : events #[0x61, 0x24, 0x7B] = [(0, 0, 1), (5, 1, 3)] := by decide +kernel
example : events #[0x24, 0x61, 0x32, 0x21] = [(6, 0, 3)] := by decide +kernel
example : events #[0x24, 0x60, 0x61] = [(6, 0, 1)] := by decide +kernel
example : events #[0x24, 0x24, 0x22] = [(0, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x24, 0xC3, 0xA9, 0x32] (fun b => if b == 0xC3 then 0x6000E9 else b.toUInt32) =
    [(6, 0, 4)] := by decide +kernel
example : events #[0x24, 0xC3, 0xA9, 0x22] = [(0, 0, 3), (1, 3, 4)] := by decide +kernel
example : events #[0x5C, 0x75, 0x30, 0x30, 0x34, 0x31, 0x22] =
    [(2, 0, 6), (0, 0, 6), (1, 6, 7)] := by decide +kernel
example : events #[0x5C, 0x75, 0x22, 0x61, 0x62, 0x63, 0x22] = [(3, 0, 6), (1, 6, 7)] := by decide +kernel
example : events #[0x5C, 0x75, 0x22] = [(3, 0, 2), (1, 2, 3)] := by decide +kernel
example : events #[0x5C] = [(2, 0, 1), (0, 0, 1), (7, 1, 1)] := by decide +kernel
example : events #[0x22] = [(1, 0, 1)] := by decide +kernel
example : events #[0x5C, 0x5C, 0x22] = [(2, 0, 2), (0, 0, 2), (1, 2, 3)] := by decide +kernel

end ParserProofs

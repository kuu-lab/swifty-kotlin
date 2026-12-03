import ParserProofs.StringBodyScan

namespace ParserProofs

def c (b : Nat) : Nat := b  -- plain byte
def q : Nat := 0x22         -- quote
def bs : Nat := 0x5C        -- backslash
def nl : Nat := 0x0A
def dq : Nat := 0x24        -- dollar
def lb : Nat := 0x7B        -- {
def ua : Nat := 0x75        -- u
def uniValid (w : Nat) (adv : Nat) : Nat := w + 256 + adv * 65536
def uniInvalid (w : Nat) : Nat := w + 512

-- simple close: [a, "] → segment(0,1) close(1,2) terminated
#eval (sbScanBody [c 0x61, q]).events == [(0, 0, 1), (1, 1, 2)]
#eval (sbScanBody [c 0x61, q]).terminated == true

-- KEY PROOF: escaped quote does NOT close: [\, ", "] → escape then close
#eval (sbScanBody [bs, q, q]).events == [(2, 0, 2), (0, 0, 2), (1, 2, 3)]

-- newline error positions preserved: [a, \n, b, "] → newline at 1, close at 3
#eval (sbScanBody [c 0x61, nl, c 0x62, q]).events == [(4, 1, 2), (0, 0, 3), (1, 3, 4)]

-- EOF unterminated without close: [a, b] → segment + unterminated at 2
#eval (sbScanBody [c 0x61, c 0x62]).events == [(0, 0, 2), (7, 2, 2)]
#eval (sbScanBody [c 0x61]).terminated == false

-- empty input → just unterminated
#eval (sbScanBody []).events == [(7, 0, 0)]

-- template start: [a, $, {] → segment, templateStart at 1
#eval (sbScanBody [c 0x61, dq, lb]).events == [(0, 0, 1), (5, 1, 3)]

-- template name: [$, a] → templateName at 0
#eval (sbScanBody [dq, c 0x61]).events == [(6, 0, 1)]

-- dollar not followed by special is content: [$, $, "] → close at 2
#eval (sbScanBody [dq, dq, q]).events == [(0, 0, 2), (1, 2, 3)]

-- valid unicode escape skips its bytes: advance 6, quote inside skipped region ignored
-- [\(uni valid adv 6), u, x, x, x, ", "] — the quote at 5 is inside escape, close at 6
def inputUni := [uniValid bs 6, ua, c 0x61, c 0x62, c 0x63, q, q]
#eval (sbScanBody inputUni).events == [(2, 0, 6), (0, 0, 6), (1, 6, 7)]

-- invalid unicode escape: quote inside the 6 skipped bytes does not close
def inputInv := [uniInvalid bs, ua, q, c 0x61, c 0x62, c 0x63, q]
#eval (sbScanBody inputInv).events == [(3, 0, 6), (1, 6, 7)]

-- invalid unicode near EOF advances only 2: rest length < 6
-- [\(inv), u, "] — rest after bs is [u, "] len 2+1=3 < 6 → adv 2; then quote at 2 closes
def inputInvShort := [uniInvalid bs, ua, q]
#eval (sbScanBody inputInvShort).events == [(3, 0, 2), (1, 2, 3)]

-- lone backslash at EOF: escape then unterminated
#eval (sbScanBody [bs]).events == [(2, 0, 1), (0, 0, 1), (7, 1, 1)]

-- close at very start
#eval (sbScanBody [q]).events == [(1, 0, 1)]

-- escaped backslash then close: [\, \, "] → escape(0,2) close(2,3)
#eval (sbScanBody [bs, bs, q]).events == [(2, 0, 2), (0, 0, 2), (1, 2, 3)]

end ParserProofs

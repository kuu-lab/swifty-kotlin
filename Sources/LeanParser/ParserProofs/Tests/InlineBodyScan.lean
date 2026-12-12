import ParserProofs.InlineAnalysis

namespace ParserProofs

-- bit helpers
def x : Nat := 0
def elseW : Nat := 16
def cfW : Nat := 32
def commaW : Nat := 64
def semiW : Nat := 128
def stopW : Nat := 256
def nlW : Nat := 512
def nlSplitW : Nat := 512 + 1024
def lp : Nat := 1
def rp : Nat := 2
def lc : Nat := 5
def rc : Nat := 6
def tmpls : Nat := 7
def tmple : Nat := 8

def P0 : IBSParams := ⟨false, false, false, false⟩
def Pi : IBSParams := ⟨true, false, false, false⟩
def Pe : IBSParams := ⟨false, true, false, false⟩
def Pall : IBSParams := ⟨true, true, true, true⟩

-- EOF: consumes everything
#eval decide (ibsScan P0 [x, x] = 2)
#eval decide (ibsScan P0 [] = 0)

-- stop oracle at boundary: [x, stop] inBlock → 1
#eval decide (ibsScan Pi [x, stopW] = 1)

-- else stops only when flag set: Pe → 1, P0 → 2
#eval decide (ibsScan Pe [x, elseW] = 1)
#eval decide (ibsScan P0 [x, elseW] = 2)

-- catch/finally stops with flag
#eval decide (ibsScan Pall [x, cfW] = 1)
#eval decide (ibsScan Pi [x, cfW] = 2)

-- comma stops with flag
#eval decide (ibsScan Pall [x, commaW] = 1)

-- boundary inside parens is consumed: [lp, elseW, rp, elseW] Pe → 3
#eval decide (ibsScan Pe [lp, elseW, rp, elseW] = 3)

-- boundary inside template is consumed: [x, tmpls, elseW, tmple, elseW] Pe → 4
#eval decide (ibsScan Pe [x, tmpls, elseW, tmple, elseW] = 4)

-- semicolon at boundary stops after consuming: [x, semi, x] → 2
#eval decide (ibsScan P0 [x, semiW, x] = 2)

-- semicolon inside parens does not stop: [lp, semi, rp, x] → 4
#eval decide (ibsScan P0 [lp, semiW, rp, x] = 4)

-- inBlock newline-split stops at boundary when body non-empty
#eval decide (ibsScan Pi [x, nlSplitW] = 1)

-- newline-split does not stop when !inBlock (uses continuation logic instead):
-- [x, nlSplit] with P0: newline bit set, no continuation → stops after x at 1
#eval decide (ibsScan P0 [x, nlSplitW] = 1)

-- !inBlock newline with continuation symbol continues:
-- contSym bit = 2048; [x, nl+contSym] → consumes both → 2
#eval decide (ibsScan P0 [x, 512 + 2048] = 2)

-- !inBlock newline while still grouped continues:
-- [lp, xnl?] — simpler: [lp, x, nlplain, rp, x] — newline inside parens ignored
#eval decide (ibsScan P0 [lp, x, 512, rp, x] = 5)

-- pending infix continues: [x, nl+pendinfix] pendInfix bit=16384 → 2
#eval decide (ibsScan P0 [x, 512 + 16384] = 2)

-- newline without continuation breaks: [x, nl, x] P0 → 1
#eval decide (ibsScan P0 [x, nlW, x] = 1)

-- ctxClause && anonFun suppresses the inBlock newline-split stop:
-- ctx=8192 anon=4096: [x, nlSplit+ctx+anon] Pi → continues → 2
#eval decide (ibsScan Pi [x, nlSplitW + 8192 + 4096] = 2)

-- ctx without anon does not suppress: [x, nlSplit+ctx] Pi → 1
#eval decide (ibsScan Pi [x, nlSplitW + 8192] = 1)

-- empty-body newline-split does not stop (nonEmpty false): first token nlSplit
-- inBlock: [nlSplit, x] → newline-split requires nonEmpty → consumes.
-- but !inBlock logic doesn't apply (Pi inBlock). → 2
#eval decide (ibsScan Pi [nlSplitW, x] = 2)

end ParserProofs

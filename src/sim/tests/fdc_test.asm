; fdc_test.asm: the floppy controller of the Zeta SBC profile (36 MSR, 37 data, 3A latch) driven as
; RomWBW fd.asm does it (no DMA, polled): the latch (500 kbit/s, motor on), SPECIFY (ND = 1),
; RECALIBRATE + SENSE INTERRUPT STATUS, READ DATA of C0 H0 R1 (N 2, EOT 1), then the same for C1 H1
; R2, then a WRITE DATA of C2 H0 R3 (bytes 0..255 twice) and its READ DATA back.
; Printed on the 16450 (68): "S0=xx P=xx" (sense: ST0, cylinder), "R ss ss ss: b0..b7" per read
; (ST0 ST1 ST2, the first 8 bytes), "W ss ss ss" for the write, "V xx" = the number of bytes of
; the read back that differ (00 = good). sim/run_fdc.sh: drive A = a 1.44 MB image.

UART	.equ	$68
LSR	.equ	UART+5
MSR	.equ	$36
DATA	.equ	$37
LATCH	.equ	$3A

	.org	$0000
	di
	ld	sp,$FF00
	ld	a,$03		; the 16450: 8N1 (the line is 115200 here anyway)
	out	(UART+3),a
	; ~3 ms: the model mounts the image at 1 ms (8 MHz: 26 T per loop)
	ld	bc,1000
w0:	dec	bc
	ld	a,b
	or	c
	jr	nz,w0

	ld	a,$20		; the latch: FDC in reset, motor off
	out	(LATCH),a
	ld	a,$A0		; run
	out	(LATCH),a
	ld	a,$A2		; 500 kbit/s, motor on (DOR_BR500)
	out	(LATCH),a

	; the four "ready changed" interrupts of the reset (fd.asm FC_RESET does the same)
	ld	b,4
sr1:	push	bc
	ld	hl,c_sense
	call	cmdout
	call	inres
	call	drain
	pop	bc
	djnz	sr1

	ld	hl,c_spec
	call	cmd
	ld	hl,c_recal
	call	cmd
	call	sense
	; as fd.asm FD_START: a latch reset (bit 7 low, then back), SPECIFY, RECALIBRATE, wait, READ ID
	ld	a,$22
	out	(LATCH),a
	ld	a,$A2
	out	(LATCH),a
	ld	b,4
sr2:	push	bc
	ld	hl,c_sense
	call	cmdout
	call	inres
	call	drain
	pop	bc
	djnz	sr2
	ld	hl,c_spec2
	call	cmd
	ld	hl,c_recal
	call	cmd
	call	sense
	ld	hl,c_rdid
	call	cmdout
	call	nullx
	ld	a,'I'
	call	putc
	call	result
	call	crlf
	ld	hl,c_rd0
	call	read
	ld	hl,c_rd1
	call	read
	; write C2 H0 R3: bytes 0..255 twice
	ld	hl,c_wr
	call	cmdout
	ld	b,0
	ld	c,2
wr1:	ld	a,b
	call	wbyte
	inc	b
	jr	nz,wr1
	dec	c
	jr	nz,wr1
	ld	a,'W'
	call	putc
	call	result
	call	crlf
	; read it back, count the bytes that differ
	ld	hl,c_rd2
	call	cmdout
	ld	hl,0
	ld	de,0		; d = errors, e = the expected byte
rb1:	call	rbyte
	jr	c,rb2
	cp	e
	jr	z,rb3
	inc	d
rb3:	inc	e
	jr	rb1
rb2:	ld	a,'V'
	call	putc
	ld	a,' '
	call	putc
	ld	a,d
	call	hex2
	call	crlf
	jr	$

; a command without execution phase: the bytes at (hl), the first = the count
cmd:	call	cmdout
	ret
cmdout:	ld	b,(hl)
	inc	hl
co1:	in	a,(MSR)
	and	$C0
	cp	$80		; RQM, to the FDC
	jr	nz,co1
	ld	a,(hl)
	out	(DATA),a
	inc	hl
	djnz	co1
	ret

; SENSE INTERRUPT STATUS until the seek is over (80 = no interrupt yet): "S0=xx P=xx"
sense:	ld	hl,c_sense
	call	cmdout
	call	inres
	ld	c,a
	cp	$80
	jr	nz,sn1
	call	drain
	jr	sense
sn1:	ld	a,c
	push	af
	ld	a,'S'
	call	putc
	ld	a,'0'
	call	putc
	ld	a,'='
	call	putc
	pop	af
	call	hex2
	ld	a,' '
	call	putc
	ld	a,'P'
	call	putc
	ld	a,'='
	call	putc
	call	inres
	call	hex2
	jp	crlf

; READ DATA (the command at hl): the 512 bytes, the first 8 kept, then the result
read:	call	cmdout
	ld	ix,buf
	ld	c,0
rd1:	call	rbyte
	jr	c,rd2
	ld	(ix+0),a
	ld	a,c
	cp	8
	jr	nc,rd1
	inc	ix
	inc	c
	jr	rd1
rd2:	ld	a,'R'
	call	putc
	call	result
	ld	a,':'
	call	putc
	ld	hl,buf
	ld	b,8
rd3:	ld	a,' '
	call	putc
	ld	a,(hl)
	call	hex2
	inc	hl
	djnz	rd3
	jp	crlf

; a data byte of the execution phase as fd.asm FXR_READ: only at MSR = F0 (RQM DIO NDM CB, no
; drive busy bits); carry = the execution phase is over (RQM DIO without NDM: the result is next)
rbyte:	in	a,(MSR)
	cp	$F0
	jr	z,rb_ok
	and	$E0
	cp	$C0
	jr	nz,rbyte
	scf
	ret
rb_ok:	in	a,(DATA)
	or	a
	ret
; a data byte to write as fd.asm FXR_WRITE: only at MSR = B0
wbyte:	push	af
wb1:	in	a,(MSR)
	cp	$B0
	jr	nz,wb1
	pop	af
	out	(DATA),a
	ret

; the 7 result bytes: ST0 ST1 ST2 printed, the rest read
result:	ld	b,7
res1:	call	inres
	ld	c,a
	ld	a,b
	cp	5
	jr	c,res2
	ld	a,' '
	call	putc
	ld	a,c
	call	hex2
res2:	djnz	res1
	ret
; fd.asm FXR_NULL: wait until RQM DIO without NDM (the result of READ ID)
nullx:	in	a,(MSR)
	and	$E0
	cp	$C0
	jr	nz,nullx
	ret

; the rest of a result, as fd.asm FOP_RES: read while RQM + DIO, done at RQM without DIO
drain:	in	a,(MSR)
	and	$C0
	cp	$80
	ret	z
	cp	$C0
	jr	nz,drain
	in	a,(DATA)
	jr	drain
inres:	in	a,(MSR)
	and	$C0
	cp	$C0		; RQM, to the CPU
	jr	nz,inres
	in	a,(DATA)
	ret

putc:	push	af
pc1:	in	a,(LSR)
	bit	5,a
	jr	z,pc1
	pop	af
	out	(UART),a
	ret
crlf:	ld	a,13
	call	putc
	ld	a,10
	jp	putc
hex2:	push	af
	rrca
	rrca
	rrca
	rrca
	call	hex1
	pop	af
hex1:	and	$0F
	add	a,$90
	daa
	adc	a,$40
	daa
	jp	putc

c_spec:	.db	3, $03, $DF, $03		; SPECIFY: SRT / HUT, HLT / ND = 1
c_recal: .db	2, $07, $00			; RECALIBRATE drive 0
c_spec2: .db	3, $03, $D0, $11		; SPECIFY as RomWBW (1.44 MB)
c_rdid:	.db	2, $4A, $00			; READ ID (MFM) head 0 drive 0
c_sense: .db	1, $08
c_rd0:	.db	9, $46, $00, 0, 0, 1, 2, 1, $1B, $FF	; READ DATA C0 H0 R1
c_rd1:	.db	9, $46, $04, 1, 1, 2, 2, 2, $1B, $FF	; READ DATA C1 H1 R2 (implied seek)
c_wr:	.db	9, $45, $00, 2, 0, 3, 2, 3, $1B, $FF	; WRITE DATA C2 H0 R3
c_rd2:	.db	9, $46, $00, 2, 0, 3, 2, 3, $1B, $FF	; READ DATA C2 H0 R3

buf	.equ	$C000

	.end

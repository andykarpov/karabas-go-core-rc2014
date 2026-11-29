; ctc_test.asm: the CTC of the Easy Z80 profile (88-8B) and the IM2 daisy chain with the SIO/2
; (Zilog order: 80 A data, 81 A control, 82 B data, 83 B control). RomWBW style timer: channel 2
; counts CLK/TRG2 (921.6 kHz) / 256 = 3600 Hz, channel 3 counts its ZC/TO by 6 = 600 Hz with
; the interrupt (vector base 00 -> channel 3 = table entry 6). The SIO A receive interrupt
; (WR2 = 10, no status affects vector) counts the typed characters. Each ISR ends with EI; RETI:
; without the RETI decode the CTC stays in service and the SIO never interrupts again.
; After ~20 ms the counts are printed on SIO A: "T=tttt S=ssss" (hex).
; sim/run_ctc.sh: the profile Easy Z80, this program as ROM page 0 (0x200000).

	.org	$0000
	di
	jp	start

	.fill	$0100-$,$FF
vectab:	.dw	isr_bad, isr_bad, isr_bad, isr_ctc3	; CTC 0-3 (base 00)
	.dw	isr_bad, isr_bad, isr_bad, isr_bad
	.dw	isr_sio, isr_sio, isr_sio, isr_sio	; SIO (WR2 = 10)
	.dw	isr_sio, isr_sio, isr_sio, isr_sio

start:
	; the Z2 memory: ROM page 0 at 0000, RAM pages 32-34 at 4000-FFFF
	xor	a
	out	($78),a
	ld	a,$20
	out	($79),a
	inc	a
	out	($7A),a
	inc	a
	out	($7B),a
	ld	a,1
	out	($7C),a
	ld	sp,$FF00
	ld	hl,0
	ld	(tcount),hl
	ld	(scount),hl
	ld	(bad),hl

	; SIO A: reset, x16 8N1, Rx on, Tx on, Rx interrupt on all characters
	ld	hl,sioa
	ld	b,sioa_n
	ld	c,$81
	otir
	; SIO B: the vector 10, no status affects vector
	ld	hl,siob
	ld	b,siob_n
	ld	c,$83
	otir

	; CTC: the vector base 00, channel 2 prescaler, channel 3 timer with the interrupt
	ld	a,$00
	out	($88),a
	ld	a,$57		; counter, rising edge, constant follows, reset
	out	($8A),a
	xor	a		; 256
	out	($8A),a
	ld	a,$D7		; + interrupt
	out	($8B),a
	ld	a,6
	out	($8B),a

	ld	a,vectab >> 8
	ld	i,a
	im	2
	ei

	; wait ~20 ms (10 MHz: 20 ms = 200000 T; the loop is 26 T)
	ld	bc,7700
wait:	dec	bc
	ld	a,b
	or	c
	jr	nz,wait
	di

	ld	hl,msg_t
	call	puts
	ld	hl,(tcount)
	call	puthex
	ld	hl,msg_s
	call	puts
	ld	hl,(scount)
	call	puthex
	ld	hl,msg_b
	call	puts
	ld	hl,(bad)
	call	puthex
	ld	a,13
	call	putc
	ld	a,10
	call	putc
halt_:	jr	halt_

isr_ctc3:
	push	af
	push	hl
	ld	hl,(tcount)
	inc	hl
	ld	(tcount),hl
	pop	hl
	pop	af
	ei
	reti

isr_sio:
	push	af
	push	hl
	in	a,($80)		; the character
	ld	hl,(scount)
	inc	hl
	ld	(scount),hl
	pop	hl
	pop	af
	ei
	reti

isr_bad:
	push	hl
	ld	hl,(bad)
	inc	hl
	ld	(bad),hl
	pop	hl
	ei
	reti

; the polled output on SIO A
putc:	push	af
pc1:	in	a,($81)
	bit	2,a
	jr	z,pc1
	pop	af
	out	($80),a
	ret
puts:	ld	a,(hl)
	or	a
	ret	z
	call	putc
	inc	hl
	jr	puts
puthex:	ld	a,h
	call	hex2
	ld	a,l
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

sioa:	.db	$18, $04,$44, $03,$C1, $05,$EA, $01,$18
sioa_n	.equ	$-sioa
siob:	.db	$18, $02,$10, $01,$00
siob_n	.equ	$-siob
msg_t:	.db	"T=",0
msg_s:	.db	" S=",0
msg_b:	.db	" B=",0

tcount	.equ	$C000
scount	.equ	$C002
bad	.equ	$C004

	.end

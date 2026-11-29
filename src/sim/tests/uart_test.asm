; uart_test.asm: the 16450 of the Zeta SBC profile (68-6F) polled as RomWBW uart.asm does it:
; the chip probe (DLAB, SCR, FCR -> IIR = 16450), 38400 8N1 (divisor 3), then "ZETA" and an echo of
; three characters (each one + 1: 'a' -> 'b'). sim/run_uart.sh runs it with the terminal line and
; with the USB serial port (--zeta-usb). This program is the ROM bank 0 (0x380000, the low 32K at
; reset); the stack is in the high 32K (the last RAM bank).

UART	.equ	$68
RBR	.equ	UART+0
THR	.equ	UART+0
DLL	.equ	UART+0
DLM	.equ	UART+1
IER	.equ	UART+1
IIR	.equ	UART+2
FCR	.equ	UART+2
LCR	.equ	UART+3
MCR	.equ	UART+4
LSR	.equ	UART+5
SCR	.equ	UART+7

	.org	$0000
	di
	ld	sp,$FF00
	; the probe of uart.asm
	xor	a
	out	(IER),a
	ld	a,$80
	out	(LCR),a
	ld	a,$5A
	out	(DLM),a
	in	a,(DLM)
	cp	$5A
	jr	nz,fail
	xor	a
	out	(LCR),a
	in	a,(IER)
	cp	$5A
	jr	z,fail
	ld	a,$5A
	out	(SCR),a
	in	a,(SCR)
	cp	$5A
	jr	nz,fail
	ld	a,$E7
	out	(FCR),a
	in	a,(IIR)
	bit	6,a
	jr	nz,fail		; a 16450 has no FIFO bits
	; 38400 8N1
	ld	a,$83
	out	(LCR),a
	ld	a,3
	out	(DLL),a
	xor	a
	out	(DLM),a
	ld	a,$03
	out	(LCR),a
	ld	a,$03
	out	(MCR),a

	ld	hl,msg
	call	puts
	ld	b,3
echo:	in	a,(LSR)
	bit	0,a
	jr	z,echo
	in	a,(RBR)
	inc	a
	call	putc
	djnz	echo
	ld	a,'.'
	call	putc
	jr	$

fail:	ld	a,'!'
	call	putc
	jr	$

putc:	push	af
pc1:	in	a,(LSR)
	bit	5,a
	jr	z,pc1
	pop	af
	out	(THR),a
	ret
puts:	ld	a,(hl)
	or	a
	ret	z
	call	putc
	inc	hl
	jr	puts

msg:	.db	"ZETA ",0

	.end

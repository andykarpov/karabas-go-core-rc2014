`timescale 1ns / 1ps
`default_nettype none
/*
 rc2014_machine.v

 The RC2014 on the board: a Z80 (T80s) with the memory cards of the three profiles and the serial
 cards; the memory itself is outside (the board SRAM, rc2014_mem), as a byte bus of 22 bits.

 Clocks: everything on clk (50 MHz) with clock enables from phase accumulators: the Z80 at
 7.3728 MHz (turbo: 14.7456 MHz) and the serial clock of the ACIA / SIO at 7.3728 MHz (the RC2014
 clock: /64 = 115200 bps), on average exact, each enable one clock of clk.

 Profiles (the memory map; the ROM images are loaded from the .kg to the addresses below):
   0 RomWBW 512K: the 512K ROM + 512K RAM module (Z2): ports 78-7B the page (0-31 ROM, 32-63 RAM)
     of the 16K windows 0000 / 4000 / 8000 / C000, port 7C bit 0 paging on; paging off (reset):
     ROM page 0 in every window. Byte address { page, a[13:0] } = 0x000000-0x0FFFFF (ROM image
     romwbw.rom at 0x000000).
   1 Classic: the pageable ROM module + 64K RAM: the ROM (16K window 0000-3FFF, ROM image bank 2 of
     the 64K image at 0x100000 = 24886009: SCM) until a write to 38-3F toggles it out (and in again);
     reset = ROM in. RAM 64K at 0x120000.
   2 Mini: ROM 8K at 0000-7FFF (mirrored; bank 0 of the image at 0x110000 = R0000009: BASIC for the
     ACIA), RAM 32K at 8000-FFFF (0x120000 + a).
   3 Easy Z80 (Sergey Kiselev): the Z2 memory of profile 0 (the same 78-7C, RAM pages at 0x080000),
     ROM pages from 0x200000 (EZZ80_easy_std.rom); Z80 at 10 MHz; the SIO/2 in the Zilog order
     (SIOMODE_STD: 80 A data, 81 A control, 82 B data, 83 B control) on 1.8432 MHz (x16 = 115200);
     the CTC at 88-8B (rc2014_ctc: CLK/TRG0-2 = 921.6 kHz, ZC/TO2 -> CLK/TRG3) ahead of the SIO in
     the IM2 daisy chain; 6F the watchdog (write only, not modelled).
   4 Z80-512K (Sergey Kiselev): the Z2 memory, ROM pages from 0x280000 (RCZ80_skz_std.rom); the
     SIO/2 / ACIA as profile 0; 6D the UART clock divider + watchdog enable register (read back; the
     divider is the clock of SIO B, a byte stream here; the watchdog is not modelled); 6E the LED.
   5 Tiny Z80 (Sergey Kiselev, Z84C15): as the Easy Z80, but ROM pages from 0x300000
     (EZZ80_tiny_std.rom), Z80 at 16 MHz (the CPU item does not change it), the CTC at 10-13, the
     SIO at 18-1B (Zilog order), the CF at 90-97; the Z84C15 registers EE / EF (SCRP / SCDP), F0 / F1
     (watchdog, RomWBW turns it off), F4 are written only (dropped); its PIO (1C-1F) is not made.
   6 Zeta SBC (Sergey Kiselev, V1; EmulatorKit rbcv2): MM_SBC (78-7B the RAM bank, 7C-7F the ROM
     bank, its bit 7 = RAM in the low 32K, the high 32K = RAM bank 15), ROM 0x380000 (ZETA_std.rom),
     RAM 0x080000; Z80 at 8 MHz; the 16450 at 68-6F (rc2014_uart: the terminal line at 115200
     whatever the divisor, or zeta_usb = the USB serial port); the DS1302 at 70-77; no SIO / ACIA,
     no interrupts (INTMODE 0); 60-63 (ParPortProp) read FF; the floppy controller at 30-3F
     (rc2014_fdc: floppy.v + pcxt_fdd of core-pcxt, drives A / B = slots 2 / 3, PHYS_FDD: physical).
 ROM is never written (the write is dropped).

 I/O (A7..A0, the RC2014 decodes 8 bits):
   00     front panel switches: read fp_sw (RomWBW: 00 the serial console, 80 SW_CRT the console on
          the TMS9918; menu boot); writes dropped
   01, 02 joystick module: joystick 1 / 2, active low (0 up, 1 down, 2 left, 3 right, 4 fire 1,
          5 fire 2)
   10-17  CF module (rc2014_cf, 8-bit IDE)
   60, 64 8242 PS/2 keyboard controller (rc2014_kbd8242, RomWBW TMSMODE_MSXKBD), only with kbd_en
   98, 99 TMS9918A (vdp18; VRAM 16K in block RAM), its frame interrupt on INT_n
   D8, D0 YM2149 (jt49, Ed Brindley module: D8 write register select / read data, D0 write data;
          3.579545 MHz / 2); port A in = the joystick of port B bit 6 (MSX style, for MSX8)
   FF, FB SN76489 sound module (jt89, RomWBW SNMODE_RC): FF the left chip, FB the right, write
          only, 3.579545 MHz
   C0     DS1302 RTC (rc2014_ds1302)
   38-3F  pageable ROM toggle (Classic)
   78-7F  Z2 page registers / paging enable (RomWBW)
   80-81  ACIA (serial = 1, Mini always) or
   80-83  SIO/2 (serial = 0): A = the terminal line, B = the USB serial port (a byte stream)
   84-87  the second SIO/2 (RomWBW SIO2 / SIO3, Fuzix tty7 / tty8): A = the ESP Wi-Fi module of the
          board (115200, its RTS holds the module), B = no line
   other  read FF (an empty bus)
 The serial card of the terminal line is the ACIA for the Mini profile (its BASIC knows the ACIA
 only), else by `serial` (0 SIO/2, 1 ACIA).

 Interrupts: the ACIA IRQ / SIO INT on INT_n (IM1 of RomWBW); an IM2 acknowledge reads the SIO
 vector. Easy Z80 (IM2): the CTC first in the daisy chain: it answers the acknowledge when it
 requests, the SIO requests only while no CTC channel is in service; RETI (ED 4D, the opcode bytes
 of two M1 cycles) ends the service of the CTC. NMI unused.

 The memory bus (registered toward the SRAM, the read data comes back registered: the Z80 reads it
 two Z80 clocks after MREQ, many clocks of clk later):
   mem_a byte address, mem_rd / mem_wr levels (mem_wr only for RAM), mem_wdata.
*/
module rc2014_machine #(
	parameter PHYS_FDD = 0           // 1: the floppy drives of the Zeta can be physical ones (Karabas Go)
) (
	input wire clk,
	input wire reset,            // the machine reset (power on, OSD Reset, profile change, ROM load)
	input wire [2:0] profile,
	input wire serial,           // 0 SIO/2, 1 ACIA (Classic / RomWBW / Z80-512K; Easy Z80 always SIO/2)
	input wire turbo,            // Z80 at 14.7456 MHz
	input wire zeta_usb,         // Zeta SBC: its 16450 on the USB serial port instead of the terminal

	output reg [21:0] mem_a = 22'd0,
	output reg mem_rd = 1'b0,
	output reg mem_wr = 1'b0,
	output reg [7:0] mem_wdata = 8'd0,
	input wire [7:0] mem_rdata,

	output wire tx_a,            // the terminal line
	input wire rx_a,
	input wire hold_a,           // the terminal asks to wait (its RTS): the ACIA / SIO A start no new frame
	// the second channel of the SIO/2: bytes of the USB serial port (kg_mcu2 port 0)
	input wire [7:0] rxb_data,
	input wire rxb_wr,
	output wire rxb_ready,
	output wire [7:0] txb_data,
	output wire txb_wr,
	input wire txb_full,

	// the ESP module of the board on the second SIO/2, channel A
	output wire esp_tx,
	input wire esp_rx,
	output wire esp_rts,         // 1: the SIO takes characters (RTS of WR5)

	input wire [7:0] fp_sw,      // the front panel switches (port 00)
	input wire [5:0] joy1,       // the joysticks: 0 up, 1 down, 2 left, 3 right, 4 fire 1, 5 fire 2 (1 = pressed)
	input wire [5:0] joy2,
	input wire [7:0] kbd_code,   // the keyboard of the 8242: PS/2 set 2 bytes
	input wire kbd_wr,
	input wire kbd_en,           // the 8242 is on the bus (Console = TMS9918); off: 60 / 64 read FF

	// the TMS9918 picture (msx_video of the top): the pixel enable, the active area, the colour
	output wire vdp_ce_pix,
	output wire vdp_hor_active,
	output wire vdp_vert_active,
	output wire [3:0] vdp_col,
	output wire [9:0] psg_sound, // the YM2149, its three channels mixed
	output wire signed [10:0] sn_left,  // the SN76489 module: the left chip (FF), the right (FB)
	output wire signed [10:0] sn_right,

	// the CF module (rc2014_cf: hdf_ata on the file mounter, slot 4 = device 0)
	input wire [1:0] img_mounted,
	input wire [63:0] img_size,
	output wire [1:0] sdc_rd,
	output wire [1:0] sdc_wr,
	output wire [31:0] sdc_sector,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_error,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data,
	output wire cf_led,
	input wire power_reset,      // the power-on reset (the CF forgets its image only then)
	input wire cf_card,          // 1: the CF card of the board (its IDE bus) instead of the image

	// the floppy drives of the Zeta (rc2014_fdc): slots 2 / 3 of the file mounter; img_size,
	// sdc_byte_addr, sdc_byte_in_data shared with the CF; busy / done / strobe only for slots 2 / 3
	input wire [1:0] fdd_img_mounted,
	output wire [1:0] fdd_sdc_rd,
	output wire [1:0] fdd_sdc_wr,
	output wire [31:0] fdd_sdc_sector,
	input wire fdd_sdc_busy,
	input wire fdd_sdc_done,
	input wire fdd_sdc_byte_in_strobe,
	output wire [7:0] fdd_sdc_byte_out_data,
	// PHYS_FDD: CMD_IMG_PHYS of kg_mcu2 and the floppy pins (high = active)
	input wire img_phys_wr,
	input wire [15:0] img_phys,
	input wire [3:0] fdd_in,
	output wire [7:0] fdd_out,

	// the IDE bus of the board (a real CF card in 8-bit mode)
	output reg [2:0] ide_a = 3'd0,
	output reg ide_cs0_n = 1'b1,
	output reg ide_rd_n = 1'b1,
	output reg ide_wr_n = 1'b1,
	output reg ide_rst_n = 1'b0,
	output reg [7:0] ide_dout = 8'd0,
	output reg ide_oe = 1'b0,
	input wire [7:0] ide_din,

	// the DS1302 (rc2014_ds1302) on the RTC RAM of kg_mcu2 (rtc_mode 1, DS1307)
	output wire [7:0] rtc_a,
	input wire [7:0] rtc_do,
	output wire [7:0] rtc_di,
	output wire rtc_cs,
	output wire rtc_wr_n,

	output wire [15:0] cpu_a,
	output wire [7:0] cpu_do,        // the simulation: the bus of the Z80
	output wire [7:0] cpu_di,
	output wire cpu_wr,
	output wire [7:0] dbg
);

localparam P_ROMWBW = 3'd0, P_CLASSIC = 3'd1, P_MINI = 3'd2, P_EASY = 3'd3, P_SKZ = 3'd4, P_TINY = 3'd5, P_ZETA = 3'd6;
wire zeta = profile == P_ZETA;
wire tiny = profile == P_TINY;
wire easy = profile == P_EASY || tiny;   // the Easy Z80 family: CTC + SIO (Zilog order) in IM2
wire z2 = profile == P_ROMWBW || easy || profile == P_SKZ;   // the Z2 512K memory

// ---------------------------------------------------------------- clock enables

// 7.3728 / 50 * 2^24 = 2473901.4; 10 / 50 * 2^24 = 3355443.2 (Easy Z80); 1.8432 MHz = INC / 4
// (the SIO of the Easy Z80); 921.6 kHz (CLK/TRG of its CTC) = 1.8432 MHz / 2
// 16 / 50 * 2^24 = 5368709.1 (Tiny Z80); 8 / 50 * 2^24 = 2684354.6 (Zeta SBC)
localparam [23:0] INC = 24'd2473901, INC_EASY = 24'd3355443, INC_SER_EASY = 24'd618475, INC_TINY = 24'd5368709,
	INC_ZETA = 24'd2684355;
reg [24:0] acc_cpu = 25'd0, acc_ser = 25'd0, acc_ser7 = 25'd0, acc_vdp = 25'd0, acc_psg = 25'd0, acc_ctc = 25'd0;
reg cpu_ce = 1'b0, ser_ce = 1'b0, ser7_ce = 1'b0, vdp_ce = 1'b0, psg_ce = 1'b0;
reg ctc_trg = 1'b0;          // 921.6 kHz, a square wave
// the TMS9918: 10.738635 MHz; the YM2149: 3.579545 MHz (its divider by 2: 1.7897725 MHz, RomWBW AY_CLK)
localparam [23:0] INC_VDP = 24'd3603288, INC_PSG = 24'd1201096;
always @(posedge clk) begin
	acc_vdp <= { 1'b0, acc_vdp[23:0] } + { 1'b0, INC_VDP };
	vdp_ce <= acc_vdp[24];
	acc_psg <= { 1'b0, acc_psg[23:0] } + { 1'b0, INC_PSG };
	psg_ce <= acc_psg[24];
	acc_cpu <= { 1'b0, acc_cpu[23:0] } + (tiny ? { 1'b0, INC_TINY } : turbo ? { INC, 1'b0 } : easy ? { 1'b0, INC_EASY } : zeta ? { 1'b0, INC_ZETA } : { 1'b0, INC });
	cpu_ce <= acc_cpu[24];
	// the serial card of the terminal line: 1.8432 MHz on the Easy Z80, else 7.3728 MHz
	acc_ser <= { 1'b0, acc_ser[23:0] } + { 1'b0, easy ? INC_SER_EASY : INC };
	ser_ce <= acc_ser[24];
	// the second SIO/2 (the ESP module): always 7.3728 MHz
	acc_ser7 <= { 1'b0, acc_ser7[23:0] } + { 1'b0, INC };
	ser7_ce <= acc_ser7[24];
	acc_ctc <= { 1'b0, acc_ctc[23:0] } + { 1'b0, INC_SER_EASY };    // 1.8432 MHz: the half periods of 921.6 kHz
	if (acc_ctc[24]) ctc_trg <= !ctc_trg;
end

// ---------------------------------------------------------------- Z80

wire m1_n, mreq_n, iorq_n, rd_n, wr_n;
wire [15:0] a;
wire [7:0] dout;
reg [7:0] din = 8'hFF;
wire int_n;

T80s #(.Mode(0), .T2Write(1), .IOWait(1)) cpu (
	.RESET_n(!reset), .CLK(clk), .CEN(cpu_ce), .WAIT_n(1'b1), .INT_n(int_n), .NMI_n(1'b1),
	.BUSRQ_n(1'b1), .M1_n(m1_n), .MREQ_n(mreq_n), .IORQ_n(iorq_n), .RD_n(rd_n), .WR_n(wr_n),
	.RFSH_n(), .HALT_n(), .BUSAK_n(), .OUT0(1'b0), .A(a), .DI(din), .DO(dout)
);
assign cpu_a = a;
assign cpu_do = dout;
assign cpu_di = din;
assign cpu_wr = !wr_n;

// ---------------------------------------------------------------- I/O strobes

wire io = !iorq_n && m1_n;
wire io_rd = io && !rd_n;
wire io_wr = io && !wr_n;
wire inta = !iorq_n && !m1_n;
reg io_rd_q = 1'b0, io_wr_q = 1'b0;
always @(posedge clk) begin
	io_rd_q <= io_rd;
	io_wr_q <= io_wr;
end
wire rd_end = io_rd_q && !io_rd;   // the end of a read (side effects of the read)
wire wr_stb = io_wr && !io_wr_q;    // the start of a write (DO is valid from T1)
wire wr_end = io_wr_q && !io_wr;    // the end of a write
reg [7:0] io_a = 8'd0;              // the port of the last read (the strobe comes after it)
always @(posedge clk)
	if (io_rd) io_a <= a[7:0];

// the serial card: the ACIA (use_acia) or the SIO/2 (sio_on); the Zeta SBC has neither (its 16450)
wire use_acia = (profile == P_MINI || (serial && !easy)) && !zeta;
wire sio_on = !use_acia && !zeta;

// RETI (ED 4D): the opcode bytes at the end of two M1 cycles in a row (the daisy chain of the CTC)
wire m1_fetch = !m1_n && !mreq_n;
reg m1_fetch_q = 1'b0, prev_ed = 1'b0;
reg reti = 1'b0;
always @(posedge clk) begin
	m1_fetch_q <= m1_fetch;
	reti <= 1'b0;
	if (m1_fetch_q && !m1_fetch) begin
		prev_ed <= din == 8'hED;
		reti <= prev_ed && din == 8'h4D;
	end
	if (reset) prev_ed <= 1'b0;
end

reg [1:0] hold_s = 2'b00;
always @(posedge clk)
	hold_s <= { hold_s[0], hold_a };

// ---------------------------------------------------------------- memory cards

reg [5:0] page [0:3];
reg paging = 1'b0;
reg rom_in = 1'b1;
// the Zeta SBC (MM_SBC, EmulatorKit rbcv2): 78-7B the RAM bank (32K, 4 bits), 7C-7F the ROM bank
// (32K, bits 3:0) with bit 7 = the RAM bank in the low 32K; the high 32K is the last RAM bank
reg [3:0] zeta_ram = 4'd0;
reg [7:0] zeta_rom = 8'd0;
initial begin
	page[0] = 6'd0; page[1] = 6'd0; page[2] = 6'd0; page[3] = 6'd0;
end

always @(posedge clk) begin
	if (reset) begin
		paging <= 1'b0;
		rom_in <= 1'b1;
		zeta_ram <= 4'd0;
		zeta_rom <= 8'd0;
		page[0] <= 6'd0; page[1] <= 6'd0; page[2] <= 6'd0; page[3] <= 6'd0;
	end
	else if (wr_stb) begin
		if (z2 && a[7:2] == 6'b011110) page[a[1:0]] <= dout[5:0];
		if (z2 && a[7:2] == 6'b011111) paging <= dout[0];
		if (profile == P_CLASSIC && a[7:3] == 5'b00111) rom_in <= !rom_in;
		if (zeta && a[7:2] == 6'b011110) zeta_ram <= dout[3:0];
		if (zeta && a[7:2] == 6'b011111) zeta_rom <= dout;
	end
end

reg [21:0] phys;
reg is_rom;
// the Z2 memory: RAM pages (32-63) at 0x080000, ROM pages (0-31) at the ROM image of the profile
// (bits 21:19: 0x000000 RomWBW, 0x200000 Easy Z80, 0x280000 Z80-512K)
wire [5:0] z2_page = paging ? page[a[15:14]] : 6'd0;
wire [2:0] rom_hi = tiny ? 3'b110 : easy ? 3'b100 : profile == P_SKZ ? 3'b101 : 3'b000;
always @* begin
	case (profile)
		P_ROMWBW, P_EASY, P_SKZ, P_TINY: begin
			is_rom = !z2_page[5];
			phys = is_rom ? { rom_hi, z2_page[4:0], a[13:0] } : { 3'b001, z2_page[4:0], a[13:0] };
		end
		P_ZETA: begin
			// ROM 0x380000 (ZETA_std.rom), RAM 0x080000 (banks 0-15), the high 32K = RAM bank 15
			is_rom = !a[15] && !zeta_rom[7];
			phys = is_rom ? { 3'b111, zeta_rom[3:0], a[14:0] } :
				{ 3'b001, a[15] ? 4'hF : zeta_ram, a[14:0] };
		end
		P_CLASSIC: begin
			is_rom = rom_in && a[15:14] == 2'b00;
			phys = is_rom ? { 8'h10, 2'b01, a[13:0] } : { 6'h12, a };
		end
		default: begin
			is_rom = !a[15];
			phys = is_rom ? { 9'h088, a[12:0] } : { 6'h12, a };   // Mini ROM: 0x110000 + a[12:0]
		end
	endcase
end

always @(posedge clk) begin
	mem_a <= phys;
	mem_rd <= !mreq_n && !rd_n;
	mem_wr <= !mreq_n && !wr_n && !is_rom && !reset;
	mem_wdata <= dout;
end

// ---------------------------------------------------------------- serial cards

wire acia_sel = use_acia && a[7:1] == 7'b1000000;
// the SIO/2: 80-83, on the Tiny Z80 18-1B
wire [5:0] sio_base = tiny ? 6'b000110 : 6'b100000;
wire sio_sel = sio_on && a[7:2] == sio_base;
wire acia_rd_sel = use_acia && io_a[7:1] == 7'b1000000;
wire sio_rd_sel = sio_on && io_a[7:2] == sio_base;

wire [7:0] acia_do, sio_do, sio_vector;
wire acia_irq, sio_int_n;
wire acia_tx, sio_tx_a;

rc2014_acia acia (
	.clk(clk), .reset(reset || !use_acia), .ce(ser7_ce),
	.a0(rd_end ? io_a[0] : a[0]), .rd_stb(rd_end && acia_rd_sel), .wr_stb(wr_stb && acia_sel),
	.din(dout), .dout(acia_do), .irq(acia_irq),
	.tx(acia_tx), .rx(rx_a), .hold(hold_s[1])
);

// the Easy Z80 has the Zilog order (a[0] = 0: data): a[0] turned for rc2014_sio (a[0] = 1: data)
wire [1:0] sio_a = rd_end ? io_a[1:0] : a[1:0];
rc2014_sio sio (
	.clk(clk), .reset(reset || !sio_on), .ce(ser_ce),
	.a({ sio_a[1], sio_a[0] ^ easy }), .rd_stb(rd_end && sio_rd_sel), .wr_stb(wr_stb && sio_sel),
	.din(dout), .dout(sio_do), .int_n(sio_int_n), .vector(sio_vector),
	.tx_a(sio_tx_a), .rx_a(sio_on ? rx_a : 1'b1),
	.rxb_data(rxb_data), .rxb_wr(rxb_wr && sio_on), .rxb_ready(sio_rxb_ready), .txb_data(sio_txb_data), .txb_wr(sio_txb_wr), .txb_full(txb_full),
	.rts_a(), .rts_b(), .hold_a(hold_s[1])
);
wire sio_rxb_ready, sio_txb_wr;
wire [7:0] sio_txb_data;

// the 16450 of the Zeta SBC (68-6F): the terminal line, or (zeta_usb) the USB serial port
wire uart_sel = zeta && a[7:3] == 5'b01101;
wire uart_rd_sel = zeta && io_a[7:3] == 5'b01101;
wire [7:0] uart_do, uart_txb_data;
wire uart_tx, uart_rxb_ready, uart_txb_wr;
rc2014_uart uart (
	.clk(clk), .reset(reset || !zeta), .ce(ser7_ce), .usb(zeta_usb),
	.a(rd_end ? io_a[2:0] : a[2:0]), .rd_stb(rd_end && uart_rd_sel), .wr_stb(wr_stb && uart_sel),
	.din(dout), .dout(uart_do),
	.tx(uart_tx), .rx(zeta && !zeta_usb ? rx_a : 1'b1), .hold(hold_s[1]),
	.rxb_data(rxb_data), .rxb_wr(rxb_wr && zeta), .rxb_ready(uart_rxb_ready),
	.txb_data(uart_txb_data), .txb_wr(uart_txb_wr), .txb_full(txb_full)
);

assign rxb_ready = zeta ? uart_rxb_ready : sio_rxb_ready && sio_on;
assign txb_wr = zeta ? uart_txb_wr : sio_txb_wr && sio_on;
assign txb_data = zeta ? uart_txb_data : sio_txb_data;

assign tx_a = zeta ? uart_tx : use_acia ? acia_tx : sio_tx_a;
// the second SIO/2 (84-87): channel A = the ESP module; channel B has no line (its byte stream is
// tied off: what it sends is dropped, it never receives)
wire sio2_sel = a[7:2] == 6'b100001;
wire sio2_rd_sel = io_a[7:2] == 6'b100001;
wire [7:0] sio2_do, sio2_vector;
wire sio2_int_n;
reg [1:0] esp_rx_s = 2'b11;
always @(posedge clk)
	esp_rx_s <= { esp_rx_s[0], esp_rx };
rc2014_sio #(.RXBUF_A(10)) sio2 (
	.clk(clk), .reset(reset), .ce(ser7_ce),
	.a(rd_end ? io_a[1:0] : a[1:0]), .rd_stb(rd_end && sio2_rd_sel), .wr_stb(wr_stb && sio2_sel),
	.din(dout), .dout(sio2_do), .int_n(sio2_int_n), .vector(sio2_vector),
	.tx_a(esp_tx), .rx_a(esp_rx_s[1]),
	.rxb_data(8'h00), .rxb_wr(1'b0), .rxb_ready(), .txb_data(), .txb_wr(), .txb_full(1'b0),
	.rts_a(esp_rts), .rts_b(), .hold_a(1'b0)
);

// the CTC of the Easy Z80 (88-8B; Tiny Z80 10-13), first in the daisy chain: the SIO waits while a
// CTC channel is in service
wire ctc_sel = easy && a[7:2] == (tiny ? 6'b000100 : 6'b100010);
wire [7:0] ctc_do, ctc_vector;
wire ctc_int, ctc_ack, ctc_ius;
rc2014_ctc ctc (
	.clk(clk), .reset(reset || !easy), .sys_ce(cpu_ce),
	.a(a[1:0]), .wr_stb(wr_stb && ctc_sel), .din(dout), .dout(ctc_do),
	.trg({ 3{ ctc_trg } }), .inta(inta), .reti(reti),
	.int_req(ctc_int), .ack(ctc_ack), .vector(ctc_vector), .ius_any(ctc_ius)
);

assign int_n = (use_acia ? !acia_irq : (sio_int_n || ctc_ius)) && !ctc_int && sio2_int_n && vdp_int_n;

// the Z80-512K: 6D the UART divider / watchdog enable register, read back
reg [7:0] skz_6d = 8'h00;
always @(posedge clk)
	if (reset)
		skz_6d <= 8'h00;
	else if (wr_stb && profile == P_SKZ && a[7:0] == 8'h6D)
		skz_6d <= dout;

// ---------------------------------------------------------------- TMS9918A, YM2149, 8242, joysticks

wire vdp_sel = a[7:1] == 7'b1001100;          // 98 / 99
wire [7:0] vdp_do;
wire vdp_int_n;
wire [13:0] vram_a;
wire [7:0] vram_do, vram_di;
wire vram_we;
kg_spram #(.DW(8), .AW(14), .WRITE_FIRST(1)) vram (
	.clk(clk), .en(1'b1), .we(vram_we), .addr(vram_a), .din(vram_do), .dout(vram_di)
);
vdp18_core #(.compat_rgb_g(0)) vdp (
	.clk_i(clk), .clk_en_10m7_i(vdp_ce), .reset_n_i(!reset),
	.csr_n_i(!(io_rd && vdp_sel)), .csw_n_i(!(io_wr && vdp_sel)), .mode_i(a[0]),
	.int_n_o(vdp_int_n), .cd_i(dout), .cd_o(vdp_do),
	.vram_we_o(vram_we), .vram_a_o(vram_a), .vram_d_o(vram_do), .vram_d_i(vram_di),
	.border_i(1'b1), .is_pal_i(1'b0), .col_o(vdp_col),
	.rgb_r_o(), .rgb_g_o(), .rgb_b_o(), .hsync_n_o(), .vsync_n_o(), .blank_n_o(),
	.hblank_o(), .vblank_o(), .comp_sync_n_o(),
	.clk_en_5m37_o(vdp_ce_pix), .hor_active_o(vdp_hor_active), .vert_active_o(vdp_vert_active)
);

// the YM2149: D8 write = register select (BDIR BC1 11), D0 write = data (10), D8 read = data (01)
wire psg_rd = io_rd && a[7:0] == 8'hD8;
wire psg_wr_a = io_wr && a[7:0] == 8'hD8;
wire psg_wr_d = io_wr && a[7:0] == 8'hD0;
wire [7:0] psg_do, psg_iob;
// MSX style joystick on port A (for MSX8): port B bit 6 picks joystick 1 / 2; 0 up 1 down 2 left
// 3 right 4 trigger A 5 trigger B, active low, bits 6 / 7 high
wire [5:0] psg_joy = psg_iob[6] ? joy2 : joy1;
jt49_bus psg (
	.rst_n(!reset), .clk(clk), .clk_en(psg_ce),
	.bdir(psg_wr_a || psg_wr_d), .bc1(psg_wr_a || psg_rd), .din(dout), .sel(1'b0),
	.dout(psg_do), .sound(psg_sound), .A(), .B(), .C(), .sample(),
	.IOA_in({ 2'b11, ~psg_joy }), .IOA_out(), .IOB_in(8'hFF), .IOB_out(psg_iob)
);

// only with the TMS console: else Fuzix finds the keyboard and moves its console to the TMS
// the SN76489 module: two chips, write only (an IN of FF / FB reads the empty bus)
jt89 sn_l (
	.rst(reset), .clk(clk), .clk_en(psg_ce),
	.wr_n(!(io_wr && a[7:0] == 8'hFF)), .cs_n(1'b0), .din(dout), .sound(sn_left), .ready()
);
jt89 sn_r (
	.rst(reset), .clk(clk), .clk_en(psg_ce),
	.wr_n(!(io_wr && a[7:0] == 8'hFB)), .cs_n(1'b0), .din(dout), .sound(sn_right), .ready()
);

// not on the Zeta SBC: its ROM probes the ParPortProp at 60 (must read FF)
wire kbd_sel = kbd_en && !zeta && (a[7:0] == 8'h60 || a[7:0] == 8'h64);
wire kbd_rd_sel = kbd_en && !zeta && (io_a == 8'h60 || io_a == 8'h64);
wire [7:0] kbd_do;
rc2014_kbd8242 kbd (
	.clk(clk), .reset(reset),
	.a2(rd_end ? io_a[2] : a[2]), .rd_stb(rd_end && kbd_rd_sel), .wr_stb(wr_stb && kbd_sel),
	.din(dout), .dout(kbd_do), .kbd_code(kbd_code), .kbd_wr(kbd_wr)
);

// ---------------------------------------------------------------- the floppy controller of the Zeta

// 30-3F on the Zeta SBC (36 MSR, 37 data, 38 DIR, 3A latch); the strobe of a read at its start
wire fdc_sel = zeta && a[7:4] == 4'h3;
wire rd_start = io_rd && !io_rd_q;
wire [7:0] fdc_do;
rc2014_fdc #(.PHYS(PHYS_FDD)) fdc (
	.clk(clk), .reset(reset || !zeta), .power_reset(power_reset),
	.a(a[3:0]), .rd_stb(rd_start && fdc_sel), .wr_stb(wr_stb && fdc_sel), .din(dout), .dout(fdc_do),
	.img_mounted(fdd_img_mounted), .img_size(img_size), .sdc_rd(fdd_sdc_rd), .sdc_wr(fdd_sdc_wr),
	.sdc_sector(fdd_sdc_sector), .sdc_busy(fdd_sdc_busy), .sdc_done(fdd_sdc_done),
	.sdc_byte_in_strobe(fdd_sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data),
	.sdc_byte_out_data(fdd_sdc_byte_out_data),
	.img_phys_wr(img_phys_wr), .img_phys(img_phys), .fdd_in(fdd_in), .fdd_out(fdd_out)
);

// ---------------------------------------------------------------- CF, DS1302

// the CF module decodes 10-17; the Tiny Z80 has it at 90-97: bit 7 turned for it
wire [7:0] cf_xor = tiny ? 8'h80 : 8'h00;
wire [7:0] cf_a = a[7:0] ^ cf_xor;
wire [7:0] cf_do;
wire cf_sel;
rc2014_cf cf (
	.clk(clk), .reset(power_reset), .bus_reset(reset),
	.a(rd_end ? io_a ^ cf_xor : cf_a), .io_rd(io_rd && !cf_card), .io_wr(io_wr && !cf_card), .rd_end(rd_end && !cf_card), .wr_end(wr_end && !cf_card),
	.din(dout), .dout(cf_do), .sel(cf_sel),
	.img_mounted(img_mounted), .img_size(img_size), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_error(sdc_error), .sdc_byte_in_strobe(sdc_byte_in_strobe),
	.sdc_byte_addr(sdc_byte_addr), .sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data),
	.led(cf_led)
);

// a real CF card (cf_card): the bus of the board, registered. CS / address follow the port decode
// (the Z80 holds A over the whole cycle: hold after the strobe), the strobes one clock after the
// I/O cycle, the write data held two clocks after the write strobe
reg [1:0] ide_wr_q = 2'b00;
reg [7:0] ide_q = 8'hFF;
always @(posedge clk) begin
	ide_a <= a[2:0];
	ide_cs0_n <= !(cf_card && cf_a[7:3] == 5'b00010);
	ide_rd_n <= !(cf_card && io_rd && cf_a[7:3] == 5'b00010);
	ide_wr_n <= !(cf_card && io_wr && cf_a[7:3] == 5'b00010);
	ide_wr_q <= { ide_wr_q[0], !ide_wr_n };
	ide_oe <= cf_card && ((io_wr && cf_a[7:3] == 5'b00010) || !ide_wr_n || ide_wr_q[0]);
	if (io_wr) ide_dout <= dout;
	ide_rst_n <= !reset;
	ide_q <= ide_din;
end

wire [7:0] rtc_port;
// C0; the Zeta SBC has it at 70-77 (the same bits, RomWBW DSRTCMODE_STD)
wire rtc_sel = a[7:0] == 8'hC0 || (zeta && a[7:3] == 5'b01110);
rc2014_ds1302 ds1302 (
	.clk(clk), .reset(reset),
	.wr_stb(wr_stb && rtc_sel), .din(dout), .dout(rtc_port),
	.rtc_a(rtc_a), .rtc_do(rtc_do), .rtc_di(rtc_di), .rtc_cs(rtc_cs), .rtc_wr_n(rtc_wr_n)
);

// ---------------------------------------------------------------- read data

always @(posedge clk) begin
	if (!mreq_n)
		din <= mem_rdata;
	else if (inta)
		din <= ctc_ack ? ctc_vector : use_acia ? 8'hFF : sio_vector;
	else if (io) begin
		if (a[7:0] == 8'h00)
			din <= fp_sw;
		else if (a[7:0] == 8'h01)
			din <= { 2'b11, ~joy1 };
		else if (a[7:0] == 8'h02)
			din <= { 2'b11, ~joy2 };
		else if (vdp_sel)
			din <= vdp_do;
		else if (a[7:0] == 8'hD8)
			din <= psg_do;
		else if (kbd_sel)
			din <= kbd_do;
		else if (acia_sel)
			din <= acia_do;
		else if (sio_sel)
			din <= sio_do;
		else if (sio2_sel)
			din <= sio2_do;
		else if (cf_sel)
			din <= cf_card ? ide_q : cf_do;
		else if (rtc_sel)
			din <= rtc_port;
		else if (uart_sel)
			din <= uart_do;
		else if (fdc_sel)
			din <= fdc_do;
		else if (ctc_sel)
			din <= ctc_do;
		else if (profile == P_SKZ && a[7:0] == 8'h6D)
			din <= skz_6d;
		else
			din <= 8'hFF;
	end
end

// { the interrupt of the serial card (ACIA / SIO), of the second SIO, of the TMS, INTA, rom_in, INT, MREQ, IORQ }
assign dbg = { (use_acia ? acia_irq : !sio_int_n), !sio2_int_n, !vdp_int_n, inta, rom_in, !int_n, !mreq_n, io };

endmodule

`timescale 1ns / 1ps
`default_nettype none
/*
 rc2014_fdc.v

 The floppy controller of the Zeta SBC (RomWBW fd.asm, FDMODE_ZETA) on the controller of
 core-pcxt (rtl/fdd, copied from core-pcxt 3453ae7): floppy.v (MiSTer PCXT, 82077 compatible; the
 Zeta runs it without DMA: SPECIFY ND = 1, the data through the data register while RQM), and
 pcxt_fdd (the disks: drives A / B = slots 2 / 3 of the file mounter; PHYS = 1, Karabas Go: a slot
 mapped to a physical drive of the floppy connector, pcxt_fdd_phys).

 Ports (the registers of floppy.v by the PC offsets 3F0-3F7):
   36 read   main status register (4)
   37        data register (5)
   38 read   digital input register (7: bit 7 disk change)
   3A write  the latch of the Zeta: 7 /RESET of the FDC, 6 DENSEL, 5:3 precompensation, 2 MINI
             (1: 250 kbit/s, 0: 500 kbit/s), 1 MOTOR (1: on), 0 TC (RomWBW does not use it: it
             reads and writes one sector, EOT = the sector)
             -> a write of the digital output register (2): motors A and B = MOTOR, ENABLE =
             /RESET, DMA / IRQ enable 1, drive 0 (the drive comes from the US bits of the
             commands), then of the configuration control register (7): the rate 2 (250 kbit/s)
             or 0 (500 kbit/s)
   other ports of 36-3F: read FF, writes dropped
 No interrupt (the Zeta runs INTMODE 0).

 Bus: rd_stb one clock at the START of a CPU read of 36-3F (the data register of floppy.v pops
 then; its byte is there one clock later and kept here: dout, valid two clocks after rd_stb until
 the next read), wr_stb one clock with din valid.
*/
module rc2014_fdc #(
	parameter PHYS = 0
) (
	input wire clk,
	input wire reset,            // the bus reset: floppy.v (its media registers survive it)
	input wire power_reset,      // pcxt_fdd (the mounted images are kept over a machine reset)

	input wire [3:0] a,          // A3..A0 (the port is 30-3F)
	input wire rd_stb,
	input wire wr_stb,
	input wire [7:0] din,
	output reg [7:0] dout = 8'hFF,

	// img_sdc: slots 2 (A) and 3 (B); busy / done / bytes only with the slot of one of them
	input wire [1:0] img_mounted,
	input wire [63:0] img_size,
	output wire [1:0] sdc_rd,
	output wire [1:0] sdc_wr,
	output wire [31:0] sdc_sector,
	input wire sdc_busy,
	input wire sdc_done,
	input wire sdc_byte_in_strobe,
	input wire [8:0] sdc_byte_addr,
	input wire [7:0] sdc_byte_in_data,
	output wire [7:0] sdc_byte_out_data,

	// PHYS: CMD_IMG_PHYS of kg_mcu2, the floppy pins (pcxt_fdd_phys: high = active)
	input wire img_phys_wr,
	input wire [15:0] img_phys,
	input wire [3:0] fdd_in,
	output wire [7:0] fdd_out
);

// the port -> the register of floppy.v
reg [2:0] io_address;
reg io_ok;
always @* begin
	io_ok = 1'b1;
	case (a)
		4'h6: io_address = 3'd4;
		4'h7: io_address = 3'd5;
		4'h8: io_address = 3'd7;
		default: begin io_address = 3'd0; io_ok = 1'b0; end
	endcase
end

// the latch: two writes of floppy.v (DOR, then CCR)
reg [1:0] lstep = 2'd0;
reg [7:0] latch = 8'h00;
always @(posedge clk) begin
	if (reset)
		lstep <= 2'd0;
	else if (wr_stb && a == 4'hA) begin
		latch <= din;
		lstep <= 2'd1;
	end
	else if (lstep != 2'd0)
		lstep <= lstep + 2'd1 == 2'd3 ? 2'd0 : lstep + 2'd1;
end

wire f_read = rd_stb && io_ok;
wire f_write_reg = wr_stb && io_ok && a == 4'h7;   // only the data register is written by the CPU
wire f_write = f_write_reg || lstep == 2'd1 || lstep == 2'd2;
wire [2:0] f_address = lstep == 2'd1 ? 3'd2 : lstep == 2'd2 ? 3'd7 : io_address;
wire [7:0] f_wdata = lstep == 2'd1 ? { 2'b00, latch[1], latch[1], 1'b1, latch[7], 2'b00 } :
	lstep == 2'd2 ? { 6'd0, latch[2] ? 2'd2 : 2'd0 } : din;

wire [7:0] f_rdata;
wire [3:0] mgmt_address;
wire mgmt_fddn, mgmt_write, mgmt_read;
wire [15:0] mgmt_writedata, mgmt_readdata;
wire [1:0] request;

floppy fdc (
	.clk(clk), .rst_n(!reset),
	.dma_req(), .dma_ack(1'b0), .dma_tc(1'b0), .dma_readdata(8'd0), .dma_writedata(),
	.irq(),
	.io_address(f_address), .io_read(f_read), .io_readdata(f_rdata), .io_write(f_write), .io_writedata(f_wdata),
	.fdd0_inserted(),
	.mgmt_address(mgmt_address), .mgmt_fddn(mgmt_fddn), .mgmt_write(mgmt_write), .mgmt_writedata(mgmt_writedata),
	.mgmt_read(mgmt_read), .mgmt_readdata(mgmt_readdata),
	.wp(2'b00), .clock_rate(28'd50000000), .request(request)
);

// the byte of a read: one clock after the strobe
reg rd_q = 1'b0;
reg io_ok_q = 1'b0;
always @(posedge clk) begin
	rd_q <= rd_stb;
	if (rd_stb) io_ok_q <= io_ok;
	if (rd_q) dout <= io_ok_q ? f_rdata : 8'hFF;
end

pcxt_fdd #(.PHYS(PHYS)) disks (
	.clk(clk), .reset(power_reset),
	.mgmt_address(mgmt_address), .mgmt_fddn(mgmt_fddn), .mgmt_write(mgmt_write), .mgmt_writedata(mgmt_writedata),
	.mgmt_read(mgmt_read), .mgmt_readdata(mgmt_readdata), .request(request),
	.img_mounted(img_mounted), .img_size(img_size), .sdc_rd(sdc_rd), .sdc_wr(sdc_wr), .sdc_sector(sdc_sector),
	.sdc_busy(sdc_busy), .sdc_done(sdc_done), .sdc_byte_in_strobe(sdc_byte_in_strobe), .sdc_byte_addr(sdc_byte_addr),
	.sdc_byte_in_data(sdc_byte_in_data), .sdc_byte_out_data(sdc_byte_out_data),
	.img_phys_wr(img_phys_wr), .img_phys(img_phys), .fdd_in(fdd_in), .fdd_out(fdd_out)
);

endmodule

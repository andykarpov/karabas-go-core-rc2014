`timescale 1ns / 1ps
`default_nettype none
/*
 rc2014_uart.v

 The 16450 UART of the Zeta SBC (68-6F, RomWBW uart.asm), no FIFO (RomWBW then sees a 16450, as
 EmulatorKit rbcv2 shows it), no interrupts (the Zeta runs INTMODE 0).

 Registers (a = A2..A0; DLAB = LCR bit 7):
   0  read RBR (the received byte, DR -> 0) / write THR; DLAB: DLL
   1  IER (4 bits, read back; no interrupts made); DLAB: DLM
   2  read IIR = 01 (no interrupt pending, no FIFO) / write FCR (dropped)
   3  LCR (read back)
   4  MCR (bits 4:0 read back: bit 5, the 16550C auto flow control, reads 0)
   5  LSR: 0 DR, 1 OE, 5 THRE, 6 TEMT
   6  MSR = B0 (DCD, DSR, CTS active; no change bits)
   7  SCR (read back)

 The line: the divisor latch is kept for the software but not used. The terminal line runs at
 115200 bps (ce = 7.3728 MHz, x64) whatever the divisor (the stock ZETA_std ROM sets 38400; the
 built-in terminal is at 115200), or (usb = 1) the byte stream of the USB serial port as SIO B
 (rxb_* / txb_*, see rc2014_sio). hold: the terminal asks to wait (no new frame starts).

 Bus: rd_stb at the END of the CPU read (the side effects), wr_stb one clock with din valid;
 dout follows a (combinational).
*/
module rc2014_uart (
	input wire clk,
	input wire reset,
	input wire ce,
	input wire usb,

	input wire [2:0] a,
	input wire rd_stb,
	input wire wr_stb,
	input wire [7:0] din,
	output reg [7:0] dout,

	output wire tx,
	input wire rx,
	input wire hold,
	input wire [7:0] rxb_data,
	input wire rxb_wr,
	output wire rxb_ready,
	output reg [7:0] txb_data = 8'd0,
	output reg txb_wr = 1'b0,
	input wire txb_full
);

reg [7:0] dll = 8'd0, dlm = 8'd0, ier = 8'd0, lcr = 8'd0, mcr = 8'd0, scr = 8'd0;
reg [7:0] rbr = 8'd0, thr = 8'd0;
reg dr = 1'b0, oe = 1'b0, thre = 1'b1;
wire dlab = lcr[7];

wire tx_busy;
reg tx_load = 1'b0;
rc2014_ser_tx stx (
	.clk(clk), .reset(reset || usb), .ce(ce), .div(7'd64),
	.load(tx_load), .data(thr), .busy(tx_busy), .tx(tx)
);
wire line_done, line_fe;
wire [7:0] line_data;
rc2014_ser_rx srx (
	.clk(clk), .reset(reset || usb), .ce(ce), .div(7'd64),
	.rx(rx), .done(line_done), .data(line_data), .frame_err(line_fe)
);

// the byte stream: one byte into an empty RBR (the port gives the byte a clock after ready)
reg b_wr_q = 1'b0;
always @(posedge clk)
	b_wr_q <= rxb_wr;
assign rxb_ready = usb && !dr && !rxb_wr && !b_wr_q;

wire rx_done = usb ? rxb_wr : line_done;
wire [7:0] rx_data = usb ? rxb_data : line_data;
wire temt = thre && (usb || (!tx_busy && !tx_load));

always @* begin
	case (a)
		3'd0: dout = dlab ? dll : rbr;
		3'd1: dout = dlab ? dlm : { 4'd0, ier[3:0] };
		3'd2: dout = 8'h01;
		3'd3: dout = lcr;
		3'd4: dout = { 3'd0, mcr[4:0] };
		3'd5: dout = { 1'b0, temt, thre, 3'd0, oe, dr };
		3'd6: dout = 8'hB0;
		default: dout = scr;
	endcase
end

always @(posedge clk) begin
	tx_load <= 1'b0;
	txb_wr <= 1'b0;
	if (reset) begin
		dll <= 8'd0; dlm <= 8'd0; ier <= 8'd0; lcr <= 8'd0; mcr <= 8'd0; scr <= 8'd0;
		dr <= 1'b0; oe <= 1'b0; thre <= 1'b1;
	end
	else begin
		// THR -> the shift register (or the byte stream)
		if (!thre && (usb ? !txb_full : (!tx_busy && !tx_load && !hold))) begin
			thre <= 1'b1;
			if (usb) begin
				txb_data <= thr;
				txb_wr <= 1'b1;
			end
			else
				tx_load <= 1'b1;
		end
		// a read and a new byte in the same clock: the new byte wins (it is not lost)
		if (rd_stb && a == 3'd0 && !dlab)
			dr <= 1'b0;
		if (rd_stb && a == 3'd5)
			oe <= 1'b0;
		if (rx_done) begin
			rbr <= rx_data;
			if (dr && !(rd_stb && a == 3'd0 && !dlab)) oe <= 1'b1;
			dr <= 1'b1;
		end
		if (wr_stb)
			case (a)
				3'd0: if (dlab) dll <= din; else begin thr <= din; thre <= 1'b0; end
				3'd1: if (dlab) dlm <= din; else ier <= din;
				3'd3: lcr <= din;
				3'd4: mcr <= din;
				3'd7: scr <= din;
				default: ;
			endcase
	end
end

endmodule

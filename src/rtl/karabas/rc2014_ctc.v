`timescale 1ns / 1ps
`default_nettype none
/*
 rc2014_ctc.v

 The Z80 CTC of the Easy Z80 (88-8B, RomWBW ctc.asm) with its part of the IM2 daisy chain.
 The channel is sp_ctc_ch of core-sprinter (karabas: renamed rc2014_ctc_ch, the logic as it is);
 the interrupt logic follows sp_z84c15 of core-sprinter.

 Channels: CLK/TRG0-2 = trg[2:0] (levels synchronous to clk), CLK/TRG3 = ZC/TO2 (the Easy Z80
 and RomWBW CTCPRECH 2 -> CTCTIMCH 3). Timer mode counts sys_ce (the Z80 clock) / 16 or / 256.

 Interrupts (Z80 CTC): ZC/TO of a channel with its interrupt enabled sets its pending bit (IP); a
 channel requests while IP and no channel 0..n is in service (IUS). int_req is the INT request of
 the CTC. The acknowledge (inta = M1 and IORQ, a level): the winner is latched while inta is low
 (so it holds through the cycle); ack = the CTC answers this acknowledge with vector = { V7:V3,
 channel, 0 }; at the end of the acknowledge its IP -> 0, IUS -> 1. reti (one clock: the CPU ran
 ED 4D) clears the IUS of the highest priority channel in service.
 ius_any: a channel is in service: the devices behind the CTC in the chain (the SIO) must not
 request (their IEI is low).
 A control word with bit 7 = 0 clears the pending interrupt of its channel (as core-sprinter).

 Bus: wr_stb one clock (the data valid), dout = the down counter of channel a (combinational).
*/
module rc2014_ctc (
	input wire clk,
	input wire reset,
	input wire sys_ce,
	input wire [1:0] a,
	input wire wr_stb,
	input wire [7:0] din,
	output wire [7:0] dout,
	input wire [2:0] trg,
	input wire inta,
	input wire reti,
	output wire int_req,
	output wire ack,
	output wire [7:0] vector,
	output wire ius_any
);

wire [7:0] q [0:3];
wire [3:0] zc, ie, vwr, off;
wire [3:0] trg4 = { zc[2], trg };

genvar i;
generate for (i = 0; i < 4; i = i + 1) begin : ch
	rc2014_ctc_ch c (
		.CLK(clk), .RESET(reset), .SYS_CE(sys_ce), .WR(wr_stb && a == i), .DI(din),
		.TRG(trg4[i]), .Q(q[i]), .ZC(zc[i]), .IE(ie[i]), .VEC_WR(vwr[i]), .INT_OFF(off[i])
	);
end endgenerate

assign dout = q[a];

reg [3:0] ip = 4'd0, ius = 4'd0;
reg [4:0] vec = 5'd0;
wire [3:0] req = ip & ~{ |ius[2:0], |ius[1:0], ius[0], 1'b0 } & ~ius;
assign int_req = |req;
assign ius_any = |ius;
wire [1:0] win = req[0] ? 2'd0 : req[1] ? 2'd1 : req[2] ? 2'd2 : 2'd3;
reg inta_q = 1'b0, ack_v = 1'b0;
reg [1:0] ack_ch = 2'd0;
assign ack = ack_v;
assign vector = { vec, ack_ch, 1'b0 };
wire [3:0] ius_first = ius & ~{ ius[2:0], 1'b0 } & ~{ ius[1:0], 2'b0 } & ~{ ius[0], 3'b0 };

integer k;
always @(posedge clk) begin
	inta_q <= inta;
	if (!inta) begin
		ack_v <= int_req;
		ack_ch <= win;
	end
	if (reset) begin
		ip <= 4'd0;
		ius <= 4'd0;
		vec <= 5'd0;
		ack_v <= 1'b0;
	end
	else begin
		if (vwr[0]) vec <= din[7:3];
		if (reti) ius <= ius & ~ius_first;
		if (inta_q && !inta && ack_v) begin
			ip[ack_ch] <= 1'b0;
			ius[ack_ch] <= 1'b1;
		end
		for (k = 0; k < 4; k = k + 1) begin
			if (off[k]) ip[k] <= 1'b0;
			if (zc[k] && ie[k]) ip[k] <= 1'b1;
		end
	end
end

endmodule

// One channel of the Z80 CTC: sp_ctc_ch.v of core-sprinter (karabas: the module name only).
// Control word (bit 0 = 1): 7 interrupt enable, 6 mode (1 counter, 0 timer), 5 prescaler
// (1 = 256, 0 = 16), 4 edge (1 rising), 3 timer trigger (1 = start at a CLK/TRG edge), 2 time constant follows,
// 1 software reset. A word with bit 0 = 0 is the vector (VEC_WR; the chip takes it at channel 0 only).
// Counter mode: every active edge of TRG decrements; timer mode: every 16 / 256 ticks of the system clock (SYS_CE,
// the Z80 clock). At 1 -> reload from the time constant and a ZC/TO pulse (constant 0 = 256). A new constant
// without a reset takes effect at the next reload. Read = the down counter.
// TRG is a level sampled on CLK. (karabas: the ports typed as wire for `default_nettype none.)
module rc2014_ctc_ch (
	input  wire       CLK,
	input  wire       RESET,
	input  wire       SYS_CE,
	input  wire       WR,
	input  wire [7:0] DI,
	input  wire       TRG,
	output wire [7:0] Q,
	output reg        ZC = 1'b0,
	output wire       IE,
	output wire       VEC_WR,
	output wire       INT_OFF
);
	reg  [7:0] ctrl = 8'd0, tc = 8'd0, cnt = 8'd0, pre = 8'd0;
	reg        wait_tc = 1'b0, run = 1'b0, armed = 1'b0;
	reg        trg_q = 1'b0;

	assign Q = cnt;
	assign IE = ctrl[7];
	assign VEC_WR = WR & ~wait_tc & ~DI[0];
	assign INT_OFF = WR & ~wait_tc & DI[0] & ~DI[7];
	wire edge_ = ctrl[4] ? (TRG & ~trg_q) : (~TRG & trg_q);
	wire pre_end = ctrl[5] ? (pre == 8'hFF) : (pre[3:0] == 4'hF);
	wire tick = run & (ctrl[6] ? edge_ : (SYS_CE & pre_end));

	always @(posedge CLK) begin
		trg_q <= TRG;
		ZC <= 1'b0;
		if (RESET) begin
			ctrl <= 8'd0; wait_tc <= 1'b0; run <= 1'b0; armed <= 1'b0; pre <= 8'd0;
		end else begin
			if (run & ~ctrl[6] & SYS_CE) pre <= pre + 8'd1;
			if (armed & edge_) begin armed <= 1'b0; run <= 1'b1; pre <= 8'd0; end
			if (tick) begin
				if (cnt == 8'd1) begin cnt <= tc; ZC <= 1'b1; end
				else cnt <= cnt - 8'd1;
			end
			if (WR) begin
				if (wait_tc) begin
					wait_tc <= 1'b0; tc <= DI;
					if (~run) begin
						cnt <= DI; pre <= 8'd0;
						if (ctrl[6] | ~ctrl[3]) run <= 1'b1; else armed <= 1'b1;
					end
				end else if (DI[0]) begin
					ctrl <= DI; wait_tc <= DI[2];
					if (DI[1]) begin run <= 1'b0; armed <= 1'b0; end
				end
			end
		end
	end
endmodule

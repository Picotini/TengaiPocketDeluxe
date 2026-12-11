// bgm_overlay: "Display BGM Title" -- shows the name of the music that the 68020
// just asked the Z80 to play, as an animated 8x8-font overlay.
//
//   [note] : Rising Sun            <- line 0: icon, " : ", title
//            Masaki Izutani        <- line 1: artist, under the title
//
// The block sits at the bottom-left of the UPRIGHT game picture with a
// MARGIN px gap to the left and bottom edges. It slides in from the left
// (fast, then easing out), rests for HOLD_FRAMES frames (4 s), then leaves
// quickly to the right. A new music command restarts it; the same command
// while it is on screen only re-arms the rest timer.
//
// ---- Orientation -------------------------------------------------------
// The core always outputs the raw 320x224 frame (x = hcnt, y = vcnt). For the
// vertical (TATE) games that raw frame holds the picture turned a quarter
// turn (MAME ROT270 data: the game's top edge is at raw x = 319, its left
// edge at raw y = 0). The Pocket scaler undoes that rotation (scaler slot 1
// in Normal mode, 2 / 0 in the TATE modes, see psikyo_pocket_top), so the
// overlay is drawn in the UPRIGHT game frame (u = left->right, v = top->bottom,
// 224 x 320) and mapped back to raw coordinates here. It therefore reads
// upright in every display mode, and is independent of the scaler slot.
//   VERT_ORIENT = 0 : u = y,       v = 319 - x   (expected for the ROT270 games)
//   VERT_ORIENT = 1 : u = 223 - y, v = x          (same, turned 180 degrees)
// Horizontal games (vertical = 0): u = x, v = y (320 x 224).
// If on hardware the text comes out upside-down, flip VERT_ORIENT.
//
// ---- Timing ------------------------------------------------------------
// Everything is pipelined on clk (clk_sys, 85.9 MHz) while x/y only change on
// ce_pix (every 12 clk), so the 7-clk pipeline settles well before the pixel
// is sampled at the next ce_pix. Outputs ovl_box / ovl_ink therefore describe
// the pixel (x, y) that was presented at least 7 clk earlier.
//
// ovl_box: pixel is inside the text block (caller dims the game picture)
// ovl_ink: pixel is a lit glyph pixel (caller draws it in white)
`default_nettype none

module bgm_overlay #(
	parameter integer VERT_ORIENT = 0,
	parameter integer HOLD_FRAMES = 240,   // 4 s at 59.92 Hz
	parameter integer MARGIN      = 2,     // px to the left and bottom edges
	parameter integer SHIFT_IN    = 2      // slide-in easing: step = distance >> SHIFT_IN (>= 1 px)
) (
	input  wire        clk,
	input  wire        reset,
	input  wire        pause,       // freezes the animation
	input  wire        enable,      // "Display BGM Title" menu option
	input  wire [2:0]  game,        // 0 = no title table for this game
	input  wire        vertical,    // 1 = TATE game (raw frame turned a quarter)

	// sound latch write (psikyo_top), one pulse per command written by the 68020
	input  wire        cmd_wr,
	input  wire [7:0]  cmd,

	// raw video position, stable for the 12 clk of a pixel
	input  wire [8:0]  x,           // hcnt, 0..319 visible
	input  wire [8:0]  y,           // vcnt, 0..223 visible
	input  wire        vblank,      // frame tick: rising edge

	output reg         ovl_box = 1'b0,
	output reg         ovl_ink = 1'b0
);

	// ------------------------------------------------------------------
	// Titles ROM
	// ------------------------------------------------------------------
	reg  [7:0]  cmd_q = 8'd0;
	wire [5:0]  trk_w;
	reg  [5:0]  cur_trk = 6'd0;
	wire [5:0]  w_chars;
	wire [6:0]  t_char;
	wire [7:0]  f_bits;

	reg  [4:0]  t_ch_r  = 5'd0;
	reg         t_line_r = 1'b0;
	reg  [6:0]  f_code_r = 7'd0;
	reg  [2:0]  f_row_r  = 3'd0;

	bgm_data u_data (
		.clk(clk),
		.game(game), .cmd(cmd_q), .trk(trk_w),
		.t_trk(cur_trk), .t_line(t_line_r), .t_ch(t_ch_r), .t_char(t_char),
		.w_trk(cur_trk), .w_chars(w_chars),
		.f_code(f_code_r), .f_row(f_row_r), .f_bits(f_bits)
	);

	// ------------------------------------------------------------------
	// Command event: the latch write has finished (falling edge), cmd_q holds
	// the last byte presented while cmd_wr was high.
	// ------------------------------------------------------------------
	reg cmd_wr_d = 1'b0, ev_d = 1'b0;
	wire ev = cmd_wr_d & ~cmd_wr;

	// ------------------------------------------------------------------
	// Animation FSM, advanced once per frame (vblank rising edge)
	// ------------------------------------------------------------------
	localparam [1:0] S_IDLE = 2'd0, S_IN = 2'd1, S_HOLD = 2'd2, S_OUT = 2'd3;

	wire [8:0] W_u = vertical ? 9'd224 : 9'd320;   // upright frame size
	wire [8:0] H_u = vertical ? 9'd320 : 9'd224;

	reg  [1:0]          st = S_IDLE;
	reg  signed [11:0]  ofs = 12'sd0;      // upright u of the block's left edge
	reg  [8:0]          hold_cnt = 9'd0;
	reg  [7:0]          vel = 8'd0;
	reg  [1:0]          start_sr = 2'b00;
	reg                 vblank_d = 1'b0;

	wire signed [11:0] target = MARGIN;
	wire signed [11:0] dst_w  = target - ofs;
	wire signed [11:0] stp_r  = dst_w >>> SHIFT_IN;
	wire signed [11:0] stp_w  = (stp_r < 12'sd1) ? 12'sd1 : stp_r;
	wire signed [11:0] w_px   = {3'b000, w_chars, 3'b000};
	wire signed [11:0] ofs_out = ofs + $signed({4'b0000, vel});

	wire ftick = vblank & ~vblank_d & ~pause;

	always @(posedge clk) begin
		vblank_d <= vblank;
		cmd_wr_d <= cmd_wr;
		ev_d     <= ev;
		if (cmd_wr) cmd_q <= cmd;
		start_sr <= {start_sr[0], 1'b0};

		if (reset || !enable) begin
			st       <= S_IDLE;
			start_sr <= 2'b00;
		end else begin
			// ev_d: trk_w (registered ROM lookup of cmd_q) is valid now
			if (ev_d && trk_w != 6'd0) begin
				if (st != S_IDLE && cur_trk == trk_w) begin
					// same music again: keep the block, re-arm the rest timer
					if (st == S_HOLD) hold_cnt <= 9'd0;
					else if (st == S_OUT) st <= S_IN;
				end else begin
					cur_trk  <= trk_w;
					st       <= S_IDLE;          // hidden until the width is known
					start_sr <= 2'b01;
				end
			end

			// two clk later w_chars (registered ROM output) matches cur_trk
			if (start_sr[1]) begin
				ofs <= -w_px;                     // fully off-screen on the left
				st  <= S_IN;
			end

			if (ftick) begin
				case (st)
					S_IN: begin
						if (dst_w <= stp_w) begin
							ofs      <= target;
							hold_cnt <= 9'd0;
							st       <= S_HOLD;
						end else
							ofs <= ofs + stp_w;
					end
					S_HOLD: begin
						if (hold_cnt >= HOLD_FRAMES - 1) begin
							vel <= 8'd2;
							st  <= S_OUT;
						end else
							hold_cnt <= hold_cnt + 9'd1;
					end
					S_OUT: begin
						ofs <= ofs_out;
						vel <= vel + 8'd3;
						if (ofs_out >= $signed({3'b000, W_u})) st <= S_IDLE;
					end
					default: ;
				endcase
			end
		end
	end

	// ------------------------------------------------------------------
	// Pixel pipeline
	// ------------------------------------------------------------------
	// A: raw (x, y) -> upright (u, v)
	reg [8:0] u_a = 9'd0, v_a = 9'd0;
	always @(posedge clk) begin
		if (vertical) begin
			if (VERT_ORIENT == 0) begin
				u_a <= y;
				v_a <= 9'd319 - x;
			end else begin
				u_a <= 9'd223 - y;
				v_a <= x;
			end
		end else begin
			u_a <= x;
			v_a <= y;
		end
	end

	// B: position relative to the block (du >= 0 right of its left edge,
	//    dv >= 0 below its top edge; the block is 16 px high)
	localparam [8:0] MARGIN9 = MARGIN;
	wire [8:0] row0 = H_u - MARGIN9 - 9'd16;
	reg signed [11:0] du_b = 12'sd0, dv_b = 12'sd0;
	always @(posedge clk) begin
		du_b <= $signed({3'b000, u_a}) - ofs;
		dv_b <= $signed({3'b000, v_a}) - $signed({3'b000, row0});
	end

	// C: cell decomposition. Cell column 0 = icon, 1 = ' ', 2 = ':', 3 = ' ',
	//    4.. = text; line 0 = title, line 1 = artist
	wire       in_v = (dv_b >= 12'sd0) && (dv_b < 12'sd16);
	wire       in_u = (du_b >= 12'sd0) && (du_b < w_px);
	wire       shown = (st != S_IDLE);
	reg        box_c = 1'b0, line_c = 1'b0;
	reg [2:0]  pc_c = 3'd0, gr_c = 3'd0;
	reg [6:0]  cc_c = 7'd0;
	always @(posedge clk) begin
		box_c  <= shown & in_u & in_v;
		line_c <= dv_b[3];
		gr_c   <= dv_b[2:0];
		pc_c   <= du_b[2:0];
		cc_c   <= du_b[9:3];
		// text ROM address (registered inside bgm_data)
		t_line_r <= dv_b[3];
		t_ch_r   <= du_b[7:3] - 5'd4;
	end

	// D: character code (text ROM data now valid)
	reg        box_d = 1'b0, line_d = 1'b0;
	reg [2:0]  pc_d = 3'd0, gr_d = 3'd0;
	reg [6:0]  cc_d = 7'd0;
	always @(posedge clk) begin
		box_d  <= box_c;
		line_d <= line_c;
		gr_d   <= gr_c;
		pc_d   <= pc_c;
		cc_d   <= cc_c;
	end
	reg [6:0] code_d;
	always @(*) begin
		if (cc_d == 7'd0 && !line_d)      code_d = 7'h7F;   // note icon
		else if (cc_d == 7'd2 && !line_d) code_d = 7'h3A;   // ':'
		else if (cc_d < 7'd4)             code_d = 7'h20;
		else                              code_d = t_char;
	end

	// E: font ROM address (registered inside bgm_data)
	reg       box_e = 1'b0;
	reg [2:0] pc_e = 3'd0;
	always @(posedge clk) begin
		f_code_r <= code_d;
		f_row_r  <= gr_d;
		box_e    <= box_d;
		pc_e     <= pc_d;
	end

	// F: font data valid -> outputs
	reg       box_f = 1'b0;
	reg [2:0] pc_f = 3'd0;
	always @(posedge clk) begin
		box_f   <= box_e;
		pc_f    <= pc_e;
		ovl_box <= box_f;
		ovl_ink <= box_f & f_bits[pc_f];
	end

endmodule
`default_nettype wire

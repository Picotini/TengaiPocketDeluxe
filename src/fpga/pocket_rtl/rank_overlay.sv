// rank_overlay: "Display Rank" -- shows the player 1 rank ("RANK 1".."RANK 4")
// below the score, top-left of the upright picture, during gameplay only.
//
// Rank source: on Gunbird, Samurai Aces and Strikers 1945 the rank follows the
// shot power level, kept by the game in 68020 work RAM as 0..3. The overlay
// does not read the RAM: it watches the CPU's own writes to that byte.
// Addresses are the "Maximum Power PL1" entries of FBNeo-cheats (same for all
// regions). The byte is at an odd address, hence the low byte of the word.
//
//   game 1  Strikers 1945   0xFE115B -> word 0x08AD
//   game 2  Samurai Aces    0xFE1B07 -> word 0x0D83
//   game 4  Gunbird         0xFE032F -> word 0x0197
//
// Tengai (game 3) has a 1..15 rank that is not the power level: not shown.
//
// "Gameplay only": the last music command sent to the Z80 must be a stage or
// boss track (names in tools/bgm/bgm_titles.json). Title, player select,
// stage clear, ranking and ending tracks hide the text.
//
// Drawing follows bgm_overlay.sv (upright coordinates, 3 lookups per pixel for
// the 1 px black outline), with its own 9x12 font in a 10 px cell.
`default_nettype none

module rank_overlay #(
	parameter integer VERT_ORIENT = 0,
	parameter integer POS_U       = 4,    // left edge of the text (upright, px)
	parameter integer POS_V       = 36    // top row of the text (upright, px)
) (
	input  wire        clk,
	input  wire        ce_pix,
	input  wire        reset,
	input  wire        enable,      // "Display Rank" menu option
	input  wire [2:0]  game,        // same numbering as bgm_overlay
	input  wire        vertical,

	// 68020 work RAM write port (word address)
	input  wire [15:0] ram_addr,
	input  wire        ram_wel,     // low byte write strobe
	input  wire [7:0]  ram_wdata,   // low byte

	// sound latch write
	input  wire        cmd_wr,
	input  wire [7:0]  cmd,

	// raw video position, changes on ce_pix only
	input  wire [8:0]  x,
	input  wire [8:0]  y,

	output reg         ovl_fill = 1'b0,
	output reg         ovl_edge = 1'b0,
	output reg  [23:0] ovl_rgb  = 24'hFFFFFF
);

	// ------------------------------------------------------------------
	// Power level: snoop the CPU writes (registered first, then compared)
	// ------------------------------------------------------------------
	reg [15:0] rank_addr;
	reg        supported;
	always @(*) begin
		supported = 1'b1;
		case (game)
			3'd1:    rank_addr = 16'h08AD;
			3'd2:    rank_addr = 16'h0D83;
			3'd4:    rank_addr = 16'h0197;
			default: begin rank_addr = 16'h0000; supported = 1'b0; end
		endcase
	end

	reg [15:0] s_addr = 16'd0;
	reg [7:0]  s_data = 8'd0;
	reg        s_we   = 1'b0;
	reg [7:0]  power  = 8'hFF;       // FF = not written since reset
	always @(posedge clk) begin
		s_addr <= ram_addr;
		s_data <= ram_wdata;
		s_we   <= ram_wel;
		if (reset)                             power <= 8'hFF;
		else if (s_we && s_addr == rank_addr)  power <= s_data;
	end

	// ------------------------------------------------------------------
	// Gameplay detection from the music commands
	// ------------------------------------------------------------------
	reg [7:0] cmd_q = 8'd0;
	reg       cmd_wr_d = 1'b0;
	reg       playing = 1'b0;

	reg stage_trk;
	always @(*) begin
		case (game)
			3'd1: stage_trk = (cmd_q >= 8'h21 && cmd_q <= 8'h28) ||
			                  (cmd_q >= 8'h2A && cmd_q <= 8'h2C);
			3'd2: stage_trk = (cmd_q >= 8'h20 && cmd_q <= 8'h30) ||
			                  cmd_q == 8'h3B || cmd_q == 8'h3C ||
			                  cmd_q == 8'h3E || cmd_q == 8'h3F;
			3'd4: stage_trk = (cmd_q >= 8'h28 && cmd_q <= 8'h2B) ||
			                  (cmd_q >= 8'h30 && cmd_q <= 8'h32) ||
			                  (cmd_q >= 8'h38 && cmd_q <= 8'h3A) || cmd_q == 8'h3E;
			default: stage_trk = 1'b0;
		endcase
	end

	always @(posedge clk) begin
		cmd_wr_d <= cmd_wr;
		if (cmd_wr) cmd_q <= cmd;
		if (reset)
			playing <= 1'b0;
		// latch write finished; only the music range 0x20..0x3F matters
		else if (cmd_wr_d && !cmd_wr && cmd_q[7:5] == 3'b001)
			playing <= stage_trk;
	end

	wire shown = enable && supported && playing && (power <= 8'd3);

	// ------------------------------------------------------------------
	// Font: 9x12, leftmost pixel = bit 8
	// ------------------------------------------------------------------
	localparam [3:0] G_R = 4'd5, G_A = 4'd6, G_N = 4'd7, G_K = 4'd8, G_SP = 4'd0;

	function [8:0] font(input [3:0] g, input [3:0] r);
		case ({g, r})
			// R
			{G_R, 4'd0}, {G_R, 4'd1}:   font = 9'b111111100;
			{G_R, 4'd2}, {G_R, 4'd3}, {G_R, 4'd4}: font = 9'b110000110;
			{G_R, 4'd5}, {G_R, 4'd6}:   font = 9'b111111100;
			{G_R, 4'd7}:                font = 9'b110110000;
			{G_R, 4'd8}:                font = 9'b110011000;
			{G_R, 4'd9}:                font = 9'b110001100;
			{G_R, 4'd10}, {G_R, 4'd11}: font = 9'b110000110;
			// A
			{G_A, 4'd0}:                font = 9'b001111000;
			{G_A, 4'd1}:                font = 9'b011111100;
			{G_A, 4'd2}, {G_A, 4'd3}, {G_A, 4'd4}, {G_A, 4'd5}: font = 9'b110000110;
			{G_A, 4'd6}, {G_A, 4'd7}:   font = 9'b111111110;
			{G_A, 4'd8}, {G_A, 4'd9}, {G_A, 4'd10}, {G_A, 4'd11}: font = 9'b110000110;
			// N
			{G_N, 4'd0}, {G_N, 4'd1}:   font = 9'b110000110;
			{G_N, 4'd2}, {G_N, 4'd3}:   font = 9'b111000110;
			{G_N, 4'd4}:                font = 9'b111100110;
			{G_N, 4'd5}, {G_N, 4'd6}:   font = 9'b110110110;
			{G_N, 4'd7}:                font = 9'b110011110;
			{G_N, 4'd8}, {G_N, 4'd9}:   font = 9'b110001110;
			{G_N, 4'd10}, {G_N, 4'd11}: font = 9'b110000110;
			// K
			{G_K, 4'd0}, {G_K, 4'd1}:   font = 9'b110000110;
			{G_K, 4'd2}:                font = 9'b110001100;
			{G_K, 4'd3}:                font = 9'b110011000;
			{G_K, 4'd4}:                font = 9'b110110000;
			{G_K, 4'd5}, {G_K, 4'd6}:   font = 9'b111100000;
			{G_K, 4'd7}:                font = 9'b110110000;
			{G_K, 4'd8}:                font = 9'b110011000;
			{G_K, 4'd9}:                font = 9'b110001100;
			{G_K, 4'd10}, {G_K, 4'd11}: font = 9'b110000110;
			// 1
			{4'd1, 4'd0}:               font = 9'b000110000;
			{4'd1, 4'd1}:               font = 9'b001110000;
			{4'd1, 4'd2}:               font = 9'b011110000;
			{4'd1, 4'd3}, {4'd1, 4'd4}, {4'd1, 4'd5}, {4'd1, 4'd6},
			{4'd1, 4'd7}, {4'd1, 4'd8}, {4'd1, 4'd9}: font = 9'b000110000;
			{4'd1, 4'd10}, {4'd1, 4'd11}: font = 9'b011111100;
			// 2
			{4'd2, 4'd0}:               font = 9'b011111100;
			{4'd2, 4'd1}:               font = 9'b111111110;
			{4'd2, 4'd2}, {4'd2, 4'd3}: font = 9'b110000110;
			{4'd2, 4'd4}:               font = 9'b000001110;
			{4'd2, 4'd5}:               font = 9'b000011100;
			{4'd2, 4'd6}:               font = 9'b000111000;
			{4'd2, 4'd7}:               font = 9'b001110000;
			{4'd2, 4'd8}:               font = 9'b011100000;
			{4'd2, 4'd9}:               font = 9'b111000000;
			{4'd2, 4'd10}, {4'd2, 4'd11}: font = 9'b111111110;
			// 3
			{4'd3, 4'd0}:               font = 9'b011111100;
			{4'd3, 4'd1}:               font = 9'b111111110;
			{4'd3, 4'd2}, {4'd3, 4'd3}, {4'd3, 4'd4}: font = 9'b000000110;
			{4'd3, 4'd5}, {4'd3, 4'd6}: font = 9'b001111100;
			{4'd3, 4'd7}, {4'd3, 4'd8}, {4'd3, 4'd9}: font = 9'b000000110;
			{4'd3, 4'd10}:              font = 9'b111111110;
			{4'd3, 4'd11}:              font = 9'b011111100;
			// 4
			{4'd4, 4'd0}:               font = 9'b000011100;
			{4'd4, 4'd1}:               font = 9'b000111100;
			{4'd4, 4'd2}:               font = 9'b001101100;
			{4'd4, 4'd3}:               font = 9'b011001100;
			{4'd4, 4'd4}, {4'd4, 4'd5}, {4'd4, 4'd6}: font = 9'b110001100;
			{4'd4, 4'd7}, {4'd4, 4'd8}: font = 9'b111111110;
			{4'd4, 4'd9}, {4'd4, 4'd10}, {4'd4, 4'd11}: font = 9'b000001100;
			default:                    font = 9'd0;
		endcase
	endfunction

	// ------------------------------------------------------------------
	// Glyph pipeline: rows y-1, y, y+1 of column x+2, one per clk
	// ------------------------------------------------------------------
	reg [3:0] ph = 4'd15;
	always @(posedge clk) ph <= ce_pix ? 4'd0 : (ph == 4'd15 ? 4'd15 : ph + 4'd1);

	wire        issue = (ph < 4'd3);
	wire signed [10:0] xs = $signed({2'b00, x}) + 11'sd2;
	wire signed [10:0] ys = $signed({2'b00, y}) + ((ph == 4'd0) ? -11'sd1 : (ph == 4'd1) ? 11'sd0 : 11'sd1);
	wire        raw_ok = (xs >= 11'sd0) && (xs < 11'sd320) && (ys >= 11'sd0) && (ys < 11'sd224);

	// A: raw -> upright
	reg [8:0] u_a = 9'd0, v_a = 9'd0;
	reg       ok_a = 1'b0;
	reg [1:0] tag_a = 2'd3;
	always @(posedge clk) begin
		ok_a  <= raw_ok & issue;
		tag_a <= issue ? ph[1:0] : 2'd3;
		if (vertical) begin
			if (VERT_ORIENT == 0) begin
				u_a <= ys[8:0];
				v_a <= 9'd319 - xs[8:0];
			end else begin
				u_a <= 9'd223 - ys[8:0];
				v_a <= xs[8:0];
			end
		end else begin
			u_a <= xs[8:0];
			v_a <= ys[8:0];
		end
	end

	// B: position relative to the text block (60 x 12)
	wire signed [10:0] du_w = $signed({2'b00, u_a}) - $signed(POS_U[10:0]);
	wire signed [10:0] dv_w = $signed({2'b00, v_a}) - $signed(POS_V[10:0]);
	reg [5:0] du_b = 6'd0;
	reg [3:0] dv_b = 4'd0;
	reg       box_b = 1'b0;
	reg [1:0] tag_b = 2'd3;
	always @(posedge clk) begin
		du_b  <= du_w[5:0];
		dv_b  <= dv_w[3:0];
		box_b <= shown && ok_a && du_w >= 11'sd0 && du_w < 11'sd60 &&
		         dv_w >= 11'sd0 && dv_w < 11'sd12;
		tag_b <= tag_a;
	end

	// C: character cell and column inside it
	reg [3:0] gl_c = G_SP, col_c = 4'd0, row_c = 4'd0;
	reg       box_c = 1'b0;
	reg [1:0] tag_c = 2'd3;
	always @(posedge clk) begin
		if      (du_b < 6'd10) begin gl_c <= G_R;  col_c <= du_b[3:0];          end
		else if (du_b < 6'd20) begin gl_c <= G_A;  col_c <= du_b - 6'd10;       end
		else if (du_b < 6'd30) begin gl_c <= G_N;  col_c <= du_b - 6'd20;       end
		else if (du_b < 6'd40) begin gl_c <= G_K;  col_c <= du_b - 6'd30;       end
		else if (du_b < 6'd50) begin gl_c <= G_SP; col_c <= du_b - 6'd40;       end
		else                   begin gl_c <= {1'b0, power[2:0]} + 4'd1; col_c <= du_b - 6'd50; end
		row_c <= dv_b;
		box_c <= box_b;
		tag_c <= tag_b;
	end

	// D: font row
	reg [8:0] bits_d = 9'd0;
	reg [3:0] col_d = 4'd0, row_d = 4'd0;
	reg       box_d = 1'b0;
	reg [1:0] tag_d = 2'd3;
	always @(posedge clk) begin
		bits_d <= font(gl_c, row_c);
		col_d  <= col_c;
		row_d  <= row_c;
		box_d  <= box_c;
		tag_d  <= tag_c;
	end

	// E: collect the three rows of the column
	reg [2:0] col    = 3'b000;
	reg [3:0] col_gr = 4'd0;
	always @(posedge clk) begin
		if (tag_d != 2'd3) col[tag_d] <= box_d && col_d < 4'd9 && bits_d[4'd8 - col_d];
		if (tag_d == 2'd1) col_gr     <= row_d;
	end

	// window of the last three columns, shifted at ce_pix
	reg [2:0] w0 = 3'b000, w1 = 3'b000, w2 = 3'b000;
	reg [3:0] g0 = 4'd0, g1 = 4'd0;
	always @(posedge clk) if (ce_pix) begin
		w2 <= w1;  w1 <= w0;  w0 <= col;
		g1 <= g0;  g0 <= col_gr;
	end

	// white at the top, gold at the bottom (BGM title is white -> blue)
	function [23:0] grad(input [3:0] r);
		case (r)
			4'd0, 4'd1:   grad = 24'hFFFFFF;
			4'd2, 4'd3:   grad = 24'hFFF6C8;
			4'd4, 4'd5:   grad = 24'hFFEC91;
			4'd6, 4'd7:   grad = 24'hFFE25A;
			4'd8, 4'd9:   grad = 24'hFFCE28;
			default:      grad = 24'hFFB400;
		endcase
	endfunction

	always @(posedge clk) begin
		ovl_fill <= w1[1];
		ovl_edge <= (|w0 | |w1 | |w2) & ~w1[1];
		ovl_rgb  <= grad(g1);
	end

endmodule
`default_nettype wire

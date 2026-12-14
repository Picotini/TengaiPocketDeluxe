// rank_overlay: "Display Rank" -- shows the player 1 rank ("P1-LV1".."P1-LV4")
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
// the 1 px black outline) with the same Press Start 2P 8x8 font.
//
// Animation: when the text appears, or when the level changes, it slides in from
// the left like the BGM title (same ease-out curve and slide_in_ms, both from
// tools/bgm/bgm_style.json through bgm_style.sv), then stays.
`default_nettype none

module rank_overlay #(
	parameter integer VERT_ORIENT = 0,
	parameter integer POS_U       = 6,    // left edge of the text (upright, px)
	parameter integer POS_V       = 38    // top row of the text (upright, px)
) (
	input  wire        clk,
	input  wire        ce_pix,
	input  wire        reset,
	input  wire        enable,      // "Display Rank" menu option
	input  wire [2:0]  game,        // same numbering as bgm_overlay
	input  wire        vertical,
	input  wire        pause,       // freezes the animation
	input  wire        vblank,      // frame tick: rising edge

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
			3'd2: stage_trk = (cmd_q >= 8'h20 && cmd_q <= 8'h2F) ||   // 0x30 = title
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
	// Slide-in, stepped once per frame. The level is sampled on the same tick,
	// so the text never changes in the middle of a picture.
	// ------------------------------------------------------------------
	localparam integer TEXT_W = 48;                  // 6 cells of 8 px
	localparam [9:0]   D_IN   = POS_U + TEXT_W + 2;  // rest -> fully off-screen

	wire [7:0]  n_in;
	wire [10:0] q_in;
	reg  [7:0]  t = 8'd0;            // frames since the slide-in started
	bgm_style u_style (
		.clk(clk), .k_in(n_in - t), .k_out(8'd0), .q_in(q_in), .q_out(),
		.pos_top(), .from_right(), .vmargin(), .hmargin(),
		.n_in(n_in), .n_out(), .hold_frames(), .grad_rgb(), .edge_rgb()
	);

	reg       visible = 1'b0;
	reg [1:0] level   = 2'd0;        // 0..3 = LV1..LV4
	reg       vblank_d = 1'b0;
	always @(posedge clk) begin
		vblank_d <= vblank;
		if (reset || !shown)
			visible <= 1'b0;
		else if (vblank && !vblank_d) begin
			if (!visible || power[1:0] != level) begin   // appears or changes
				visible <= 1'b1;
				level   <= power[1:0];
				t       <= 8'd0;
			end else if (t < n_in && !pause)
				t <= t + 8'd1;
		end
	end

	// displacement = D_IN * (1 - t/n_in)^2, towards the left
	reg [20:0] p_in = 21'd0;
	reg signed [11:0] ofs = 12'sd0;  // upright u of the first cell's left edge
	always @(posedge clk) begin
		p_in <= D_IN * q_in;
		ofs  <= $signed(POS_U[11:0]) - $signed({2'b00, p_in[19:10]});
	end

	// ------------------------------------------------------------------
	// "P1-LVn" in Press Start 2P 8x8 (SIL OFL 1.1, see
	// tools/bgm/OFL-PressStart2P.txt); bit 0 = leftmost pixel
	// ------------------------------------------------------------------
	function [7:0] glyph(input [7:0] ch, input [2:0] r);
		reg [63:0] rows;             // row 7 ... row 0
		begin
			case (ch)
				"P":     rows = 64'h0003033F6363633F;
				"L":     rows = 64'h007E060606060606;
				"V":     rows = 64'h00081C3E77636363;
				"-":     rows = 64'h000000007E000000;
				"1":     rows = 64'h007E181818181C18;
				"2":     rows = 64'h007F071E3C70633E;
				"3":     rows = 64'h003E63603C18307E;
				"4":     rows = 64'h0030307F33363C38;
				default: rows = 64'd0;
			endcase
			glyph = rows[{r, 3'b000} +: 8];
		end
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

	// B: position relative to the text block (48 x 8)
	wire signed [11:0] du_w = $signed({3'b000, u_a}) - ofs;
	wire signed [11:0] dv_w = $signed({3'b000, v_a}) - $signed(POS_V[11:0]);
	reg [5:0] du_b = 6'd0;
	reg [2:0] dv_b = 3'd0;
	reg       box_b = 1'b0;
	reg [1:0] tag_b = 2'd3;
	always @(posedge clk) begin
		du_b  <= du_w[5:0];
		dv_b  <= dv_w[2:0];
		box_b <= visible && ok_a && du_w >= 12'sd0 && du_w < $signed(TEXT_W[11:0]) &&
		         dv_w >= 12'sd0 && dv_w < 12'sd8;
		tag_b <= tag_a;
	end

	// C: character of the cell
	reg [7:0] ch_c = 8'd0;
	reg [2:0] col_c = 3'd0, row_c = 3'd0;
	reg       box_c = 1'b0;
	reg [1:0] tag_c = 2'd3;
	always @(posedge clk) begin
		case (du_b[5:3])
			3'd0:    ch_c <= "P";
			3'd1:    ch_c <= "1";
			3'd2:    ch_c <= "-";
			3'd3:    ch_c <= "L";
			3'd4:    ch_c <= "V";
			default: ch_c <= "1" + {6'd0, level};
		endcase
		col_c <= du_b[2:0];
		row_c <= dv_b;
		box_c <= box_b;
		tag_c <= tag_b;
	end

	// D: font row
	reg [7:0] bits_d = 8'd0;
	reg [2:0] col_d = 3'd0, row_d = 3'd0;
	reg       box_d = 1'b0;
	reg [1:0] tag_d = 2'd3;
	always @(posedge clk) begin
		bits_d <= glyph(ch_c, row_c);
		col_d  <= col_c;
		row_d  <= row_c;
		box_d  <= box_c;
		tag_d  <= tag_c;
	end

	// E: collect the three rows of the column
	reg [2:0] col    = 3'b000;
	reg [2:0] col_gr = 3'd0;
	always @(posedge clk) begin
		if (tag_d != 2'd3) col[tag_d] <= box_d && bits_d[col_d];
		if (tag_d == 2'd1) col_gr     <= row_d;
	end

	// window of the last three columns, shifted at ce_pix
	reg [2:0] w0 = 3'b000, w1 = 3'b000, w2 = 3'b000;
	reg [2:0] g0 = 3'd0, g1 = 3'd0;
	always @(posedge clk) if (ce_pix) begin
		w2 <= w1;  w1 <= w0;  w0 <= col;
		g1 <= g0;  g0 <= col_gr;
	end

	// white at the top, gold at the bottom (BGM title is white -> blue)
	function [23:0] grad(input [2:0] r);
		case (r)
			3'd0:    grad = 24'hFFFFFF;
			3'd1:    grad = 24'hFFF8D2;
			3'd2:    grad = 24'hFFF0A5;
			3'd3:    grad = 24'hFFE878;
			3'd4:    grad = 24'hFFDA46;
			3'd5:    grad = 24'hFFC71E;
			default: grad = 24'hFFB400;
		endcase
	endfunction

	always @(posedge clk) begin
		ovl_fill <= w1[1];
		ovl_edge <= (|w0 | |w1 | |w2) & ~w1[1];
		ovl_rgb  <= grad(g1);
	end

endmodule
`default_nettype wire

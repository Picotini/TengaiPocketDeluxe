// tb_rank_overlay: real 456x262 raster (one pixel every 12 clk). Drives work
// RAM writes and music commands, then checks the upright picture of one frame.
// +OUT=<file> dumps each shown frame (1 byte per upright pixel: 0 none,
// 1 outline, 2 fill) appended, 224x320.
`timescale 1ns/1ps
module tb_rank_overlay;
	logic clk = 0;
	always #5.82 clk = ~clk;

	integer sub = 0;
	logic reset = 1, enable = 1, vertical = 1, pause = 0;
	wire vblank = (y >= 224);
	logic [2:0] game = 3'd1;
	logic [15:0] ram_addr = 0;
	logic ram_wel = 0, cmd_wr = 0;
	logic [7:0] ram_wdata = 0, cmd = 0;
	logic [8:0] x = 0, y = 0;
	wire ovl_fill, ovl_edge;
	wire [23:0] ovl_rgb;
	wire ce_pix = (sub == 11);

	rank_overlay dut (.clk, .ce_pix, .reset, .enable, .game, .vertical, .pause, .vblank,
		.ram_addr, .ram_wel, .ram_wdata, .cmd_wr, .cmd, .x, .y,
		.ovl_fill, .ovl_edge, .ovl_rgb);

	always @(posedge clk) begin
		sub <= (sub == 11) ? 0 : sub + 1;
		if (sub == 11) begin
			if (x == 455) begin x <= 0; y <= (y == 261) ? 9'd0 : y + 1; end
			else x <= x + 1;
		end
	end

	// upright frame (vertical game: u = y, v = 319 - x)
	byte fbuf [0:224*320-1];
	always @(posedge clk) if (sub == 11 && x < 320 && y < 224)
		fbuf[(319 - x)*224 + y] = ovl_fill ? 8'd2 : ovl_edge ? 8'd1 : 8'd0;

	integer errors = 0, fd;
	string outfile;

	task automatic poke(input [15:0] a, input [7:0] d);
		@(negedge clk); ram_addr = a; ram_wdata = d; ram_wel = 1;
		@(negedge clk); ram_wel = 0; ram_addr = 16'h1234; ram_wdata = 8'hAA;
	endtask
	task automatic music(input [7:0] c);
		@(negedge clk); cmd = c; cmd_wr = 1;
		repeat (3) @(negedge clk); cmd_wr = 0;
		repeat (3) @(negedge clk);
	endtask

	// wait for one complete frame, then check it
	task automatic check(input string name, input bit expect_shown);
		integer n, u, v, umin, umax, vmin, vmax;
		repeat (20) begin wait (y == 230); wait (y == 0); end   // past the slide-in
		wait (y == 230);
		n = 0; umin = 999; umax = -1; vmin = 999; vmax = -1;
		for (v = 0; v < 320; v++) for (u = 0; u < 224; u++) if (fbuf[v*224+u] == 2) begin
			n++;
			if (u < umin) umin = u; if (u > umax) umax = u;
			if (v < vmin) vmin = v; if (v > vmax) vmax = v;
		end
		if ((n > 0) != expect_shown) begin errors++; $display("FAIL %s: %0d fill px", name, n); end
		else if (expect_shown && (umin != 6 || vmin != 38 || vmax != 44 || umax < 50 || umax > 53)) begin
			errors++; $display("FAIL %s: box u %0d..%0d v %0d..%0d", name, umin, umax, vmin, vmax);
		end else $display("ok   %s (%0d px, u %0d..%0d v %0d..%0d)", name, n, umin, umax, vmin, vmax);
		if (expect_shown && fd) for (v = 0; v < 320*224; v++) $fwrite(fd, "%c", fbuf[v]);
	endtask

	// one frame at a time: leftmost / rightmost fill pixel of the next picture
	integer left, right;
	task automatic frame;
		integer u, v;
		wait (y == 0); wait (y == 230);
		left = 999; right = -1;
		for (v = 0; v < 320; v++) for (u = 0; u < 224; u++) if (fbuf[v*224+u] == 2) begin
			if (u < left) left = u; if (u > right) right = u;
		end
	endtask
	task automatic check_slide(input string name);
		integer i, prev, moving;
		frame();   // the old picture: the change is taken at the next vblank
		prev = -1; moving = 0;
		for (i = 0; i < 24; i++) begin
			frame();
			if (right >= 0 && right < prev) begin errors++; $display("FAIL %s: moves left", name); end
			if (right >= 0 && right < 50) moving++;
			if (right >= 0) prev = right;
		end
		if (moving < 5 || left != 6) begin errors++; $display("FAIL %s: %0d moving frames, rest %0d", name, moving, left); end
		else $display("ok   %s (%0d moving frames, rest u %0d)", name, moving, left);
	endtask

	initial begin
		fd = 0;
		if ($value$plusargs("OUT=%s", outfile)) fd = $fopen(outfile, "wb");
		repeat (20) @(posedge clk); reset = 0;

		music(8'h21);            check("no power byte written yet", 0);
		poke(16'h08AD, 8'd0);    check_slide("slide-in on first appearance");
		poke(16'h08AD, 8'd1);    check_slide("slide-in on level change");
		poke(16'h08AD, 8'd1);    frame();
		if (left != 6) begin errors++; $display("FAIL same level restarts"); end
		else $display("ok   same level does not restart");
		poke(16'h08AD, 8'd0);    check("Strikers rank 1", 1);
		poke(16'h08AD, 8'd1);    check("Strikers rank 2", 1);
		poke(16'h08AD, 8'd2);    check("Strikers rank 3", 1);
		poke(16'h08AD, 8'd3);    check("Strikers rank 4", 1);
		poke(16'h08AC, 8'd0);    check("other address ignored", 1);
		music(8'h05);            check("sound effect ignored", 1);
		music(8'h2E);            check("stage clear hides", 0);
		music(8'h2A);            check("boss track shows", 1);
		music(8'h30);            check("title hides", 0);
		music(8'h22); enable = 0; check("menu off", 0);
		enable = 1;              check("menu on again", 1);
		poke(16'h08AD, 8'h7F);   check("out of range value", 0);

		reset = 1; repeat (5) @(posedge clk); reset = 0;
		game = 3'd2; poke(16'h0D83, 8'd1); music(8'h20); check("Samurai Aces", 1);
		music(8'h30);            check("Samurai Aces title hides", 0);
		game = 3'd4; poke(16'h0197, 8'd2); music(8'h28); check("Gunbird", 1);
		music(8'h23);            check("Gunbird ending hides", 0);
		game = 3'd3; music(8'h21); check("Tengai unsupported", 0);

		if (errors == 0) $display("ALL PASS"); else $display("%0d FAIL", errors);
		$finish;
	end
endmodule

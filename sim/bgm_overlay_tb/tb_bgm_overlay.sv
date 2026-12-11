// tb_bgm_overlay: drives bgm_overlay with the real 456x262 raster (one pixel
// every 12 clk, like clk_sys / ce_pix), sends sound-latch commands and dumps
// selected frames as one byte per raw pixel (0 = none, 1 = box, 2 = ink) for
// sim/bgm_overlay_tb/check.py, which rotates them upright and checks them.
//
// Events (frame numbers count vblank rising edges after reset):
//   frame  3: command 0x21 (Rising Sun)    -> slide-in, rest, slide-out
//   frame 20: command 0x30 (In The Name of Strikers) while 0x21 is still resting
//   frame 40: command 0x05 (not a music command)  -> ignored
// A dump of the whole run, one file per frame, goes to $BGM_OUT/f<N>.bin
`timescale 1ns/1ps
module tb_bgm_overlay;
	parameter VERTICAL = 1;
	parameter VERT_ORIENT = 0;
	parameter NFRAMES = 300;
	integer scen = 0;

	logic clk = 0;
	always #5.82 clk = ~clk;

	logic reset = 1, pause = 0, enable = 1, vertical = VERTICAL;
	logic [2:0] game = 3'd1;
	logic cmd_wr = 0;
	logic [7:0] cmd = 0;
	logic [8:0] x = 0, y = 0;
	logic vblank = 0;
	wire ovl_box, ovl_ink;

	bgm_overlay #(.VERT_ORIENT(VERT_ORIENT)) dut (
		.clk(clk), .reset(reset), .pause(pause), .enable(enable), .game(game),
		.vertical(vertical), .cmd_wr(cmd_wr), .cmd(cmd), .x(x), .y(y),
		.vblank(vblank), .ovl_box(ovl_box), .ovl_ink(ovl_ink));

	integer frame = 0, cyc = 0, fd = 0;
	string outdir;
	integer hold_start = -1, hold_end = -1, first_vis = -1, last_vis = -1;
	bit any_vis;

	task automatic send(input [7:0] c, input integer nclk);
		begin
			cmd <= c; cmd_wr <= 1;
			repeat (nclk) @(posedge clk);
			cmd_wr <= 0;
		end
	endtask

	initial begin
		if (!$value$plusargs("OUT=%s", outdir)) outdir = ".";
		if (!$value$plusargs("SCEN=%d", scen)) scen = 0;
		repeat (20) @(posedge clk);
		reset <= 0;
	end


	// stimulus: commands are sent 3000 clk into the given frame (mid-picture)
	task automatic at_frame(input integer f, input [7:0] c, input integer nclk);
		begin
			wait (frame == f);
			repeat (3000) @(posedge clk);
			send(c, nclk);
		end
	endtask
	initial begin
		wait (!reset);
		at_frame(3, 8'h21, 2);
		if (scen == 1) begin
			at_frame(20, 8'h30, 1);
			at_frame(60, 8'h30, 3);
			at_frame(80, 8'h05, 1);
		end
	end

	// raster: x/y change every 12 clk
	integer sub = 0;
	always @(posedge clk) begin
		sub <= (sub == 11) ? 0 : sub + 1;
		if (sub == 11) begin
			if (x == 455) begin
				x <= 0;
				if (y == 261) begin y <= 0; end else y <= y + 1;
			end else x <= x + 1;
		end
	end
	always @(*) vblank = (y >= 224);

	// per-frame dump: sample at sub==11 (last clk before x changes)
	byte fbuf [0:320*224-1];
	bit  frame_any;
	always @(posedge clk) if (sub == 11 && x < 320 && y < 224) begin
		fbuf[y*320 + x] = ovl_ink ? 2 : ovl_box ? 1 : 0;
		if (ovl_box) frame_any = 1;
	end

	// frame boundary = y wraps to 224 (vblank rises)
	logic vb_d = 0;
	always @(posedge clk) begin
		vb_d <= vblank;
		if (vblank && !vb_d && !reset) begin
			// frame just completed: dump it
			fd = $fopen($sformatf("%s/f%0d.bin", outdir, frame), "wb");
			for (int i = 0; i < 320*224; i++) $fwrite(fd, "%c", fbuf[i]);
			$fclose(fd);
			if (frame_any) begin
				if (first_vis < 0) first_vis = frame;
				last_vis = frame;
			end
			frame_any = 0;
			frame = frame + 1;
			if (frame == ((scen == 1) ? 130 : NFRAMES)) begin
				$display("first visible frame %0d, last visible frame %0d", first_vis, last_vis);
				$display("DONE frames=%0d", frame);
				$finish;
			end
		end
	end
endmodule

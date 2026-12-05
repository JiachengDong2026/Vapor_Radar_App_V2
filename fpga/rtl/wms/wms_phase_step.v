`default_nettype none
// Prepare the step for the next DAC update in the existing DAC pipeline gap.
// The caller consumes the pair atomically on a successfully scheduled sample.
module wms_phase_step #(
    parameter integer W = 37,
    parameter [W-1:0] MODULUS = 37'd100000000000
)(
    input wire clk,
    input wire [W-1:0] residue, fraction,
    input wire [31:0] increment,
    output reg [W-1:0] next_residue,
    output reg [31:0] next_step
);
    reg [W:0] total;
    wire carry = total >= {1'b0, MODULUS};
    always @(posedge clk) begin
        total <= {1'b0, residue} + {1'b0, fraction};
        next_residue <= carry ? total - MODULUS : total;
        next_step <= increment + carry;
    end
endmodule
`default_nettype wire

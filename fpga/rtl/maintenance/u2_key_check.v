`default_nettype none
// One SHA-256 block for a 32-byte operator credential. Only its public digest
// is stored in the installed design. Inputs have already been byte ordered.
module u2_key_check(input wire clk,rst_n,start,input wire [255:0] key_words,
    output reg done, output reg [255:0] digest);
    localparam [255:0] IV=256'h6a09e667bb67ae853c6ef372a54ff53a510e527f9b05688c1f83d9ab5be0cd19;
    reg [31:0] a,b,c,d,e,f,g,h,w[0:15];
    reg [31:0] p,q,s,t,u,v;
    reg [5:0] round_count;
    reg [2:0] state;
    integer i;
    function [31:0] rot;
        input [31:0] val; input integer n;
        begin rot=(val>>n)|(val<<(32-n)); end
    endfunction
    function [31:0] constant_word;
        input [5:0] n;
        begin case(n)
            6'd0: constant_word=32'h428a2f98;
            6'd1: constant_word=32'h71374491;
            6'd2: constant_word=32'hb5c0fbcf;
            6'd3: constant_word=32'he9b5dba5;
            6'd4: constant_word=32'h3956c25b;
            6'd5: constant_word=32'h59f111f1;
            6'd6: constant_word=32'h923f82a4;
            6'd7: constant_word=32'hab1c5ed5;
            6'd8: constant_word=32'hd807aa98;
            6'd9: constant_word=32'h12835b01;
            6'd10: constant_word=32'h243185be;
            6'd11: constant_word=32'h550c7dc3;
            6'd12: constant_word=32'h72be5d74;
            6'd13: constant_word=32'h80deb1fe;
            6'd14: constant_word=32'h9bdc06a7;
            6'd15: constant_word=32'hc19bf174;
            6'd16: constant_word=32'he49b69c1;
            6'd17: constant_word=32'hefbe4786;
            6'd18: constant_word=32'h0fc19dc6;
            6'd19: constant_word=32'h240ca1cc;
            6'd20: constant_word=32'h2de92c6f;
            6'd21: constant_word=32'h4a7484aa;
            6'd22: constant_word=32'h5cb0a9dc;
            6'd23: constant_word=32'h76f988da;
            6'd24: constant_word=32'h983e5152;
            6'd25: constant_word=32'ha831c66d;
            6'd26: constant_word=32'hb00327c8;
            6'd27: constant_word=32'hbf597fc7;
            6'd28: constant_word=32'hc6e00bf3;
            6'd29: constant_word=32'hd5a79147;
            6'd30: constant_word=32'h06ca6351;
            6'd31: constant_word=32'h14292967;
            6'd32: constant_word=32'h27b70a85;
            6'd33: constant_word=32'h2e1b2138;
            6'd34: constant_word=32'h4d2c6dfc;
            6'd35: constant_word=32'h53380d13;
            6'd36: constant_word=32'h650a7354;
            6'd37: constant_word=32'h766a0abb;
            6'd38: constant_word=32'h81c2c92e;
            6'd39: constant_word=32'h92722c85;
            6'd40: constant_word=32'ha2bfe8a1;
            6'd41: constant_word=32'ha81a664b;
            6'd42: constant_word=32'hc24b8b70;
            6'd43: constant_word=32'hc76c51a3;
            6'd44: constant_word=32'hd192e819;
            6'd45: constant_word=32'hd6990624;
            6'd46: constant_word=32'hf40e3585;
            6'd47: constant_word=32'h106aa070;
            6'd48: constant_word=32'h19a4c116;
            6'd49: constant_word=32'h1e376c08;
            6'd50: constant_word=32'h2748774c;
            6'd51: constant_word=32'h34b0bcb5;
            6'd52: constant_word=32'h391c0cb3;
            6'd53: constant_word=32'h4ed8aa4a;
            6'd54: constant_word=32'h5b9cca4f;
            6'd55: constant_word=32'h682e6ff3;
            6'd56: constant_word=32'h748f82ee;
            6'd57: constant_word=32'h78a5636f;
            6'd58: constant_word=32'h84c87814;
            6'd59: constant_word=32'h8cc70208;
            6'd60: constant_word=32'h90befffa;
            6'd61: constant_word=32'ha4506ceb;
            6'd62: constant_word=32'hbef9a3f7;
            6'd63: constant_word=32'hc67178f2;
        endcase end
    endfunction
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin state<=0; done<=0; digest<=0; round_count<=0; end
        else begin
            done<=0;
            case(state)
                0: if (start) begin
                    for(i=0;i<8;i=i+1) w[i]<=key_words[255-i*32 -:32];
                    w[8]<=32'h80000000;
                    for(i=9;i<15;i=i+1) w[i]<=0;
                    w[15]<=256; {a,b,c,d,e,f,g,h}<=IV; round_count<=0; state<=1;
                end
                1: begin
                    p<=h+constant_word(round_count);
                    q<=(rot(e,6)^rot(e,11)^rot(e,25))+((e&f)^(~e&g));
                    t<=(rot(a,2)^rot(a,13)^rot(a,22))+((a&b)^(a&c)^(b&c));
                    u<=w[0]+(rot(w[1],7)^rot(w[1],18)^(w[1]>>3));
                    v<=w[9]+(rot(w[14],17)^rot(w[14],19)^(w[14]>>10)); state<=2;
                end
                2: begin s<=p+q; p<=w[0]; state<=3; end
                3: begin s<=s+p; state<=4; end
                4: begin
                    a<=s+t;b<=a;c<=b;d<=c;e<=d+s;f<=e;g<=f;h<=g;
                    for(i=0;i<15;i=i+1) w[i]<=w[i+1];
                    w[15]<=u+v; round_count<=round_count+1'b1; state<=round_count==63 ? 5 : 1;
                end
                5: begin
                    digest<={a+IV[255:224],b+IV[223:192],c+IV[191:160],d+IV[159:128],
                        e+IV[127:96],f+IV[95:64],g+IV[63:32],h+IV[31:0]};
                    state<=0; done<=1;
                end
                default: state<=0;
            endcase
        end
    end
endmodule
`default_nettype wire

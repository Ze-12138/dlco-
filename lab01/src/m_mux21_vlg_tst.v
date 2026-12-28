`timescale 10 ns/1 ps
module m_mux21_vlg_tst();
    reg a;
    reg b;
    reg s;
    wire y;
   m_mux21 i1(
            .a(a),
            .b(b),
            .s(s),
            .y(y));
  initial  begin
    s=0;a=0;b=0;#10;
            b=1;#10;
            
        a=1;b=0;#10;
        
            b=1;#10;
     s=1;a=0;b=0;#10;
            b=1;#10;
          a=1;b=0;#10;
              b=1;#10;
     end
     endmodule
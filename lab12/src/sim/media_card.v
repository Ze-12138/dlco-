// Compile as SystemVerilog (Vivado File Type: SystemVerilog, or iverilog -g2012).
`timescale 1ns/1ps
// SDHC SPI mode 0 simulation. Response bytes and sector CRC come from an
// independent fixture generator. Delayed R1 and FE exercise both wait states.
module sd_card(input wire sck,cs_n,mosi,input wire corrupt,output reg miso=1);
    reg [7:0] image[0:106397];
    initial $readmemh("sectors.hex",image);
    integer bits=0,k=0,p=0,n=0,blocks=0,idx,cmdno,starts=0;
    reg [47:0] packet=0;
    reg [7:0] resp[0:530];
    reg [31:0] lba;
    reg [7:0] b;
    always @(posedge cs_n) begin bits=0; k=0; p=0; n=0; miso=1; end
    always @(posedge sck) if(!cs_n) begin
        packet={packet[46:0],mosi};
        bits=bits+1;
        if(bits==8) begin
            bits=0;
            if(n!=0) begin
                p=p+1;
                if(p>=n) begin p=0; n=0; k=0; end
            end else begin
                if(k!=0 || packet[7:6]==2'b01) k=k+1;
                if(k==6) begin
                    k=0; p=0; n=2; resp[0]=255; resp[1]=0;
                    cmdno=packet[45:40]; lba=packet[39:8];
                    case(cmdno)
                        0: begin
                            if(packet!==48'h400000000095) $fatal(1,"CMD0 CRC");
                            resp[1]=1; starts=starts+1;
                        end
                        8: begin
                            if(packet!==48'h48000001aa87) $fatal(1,"CMD8 CRC");
                            resp[1]=1; resp[2]=0; resp[3]=0; resp[4]=1; resp[5]=170; n=6;
                        end
                        55: resp[1]=1;
                        41: if(!lba[30]) $fatal(1,"HCS");
                        58: begin resp[2]=192; resp[3]=255; resp[4]=128; resp[5]=0; n=6; end
                        17: begin
                            blocks=blocks+1;
                            case(lba)
                                
// Expanded lookup.svh
0: idx=0;
2048: idx=1;
2080: idx=2;
4128: idx=3;
4136: idx=4;
4137: idx=5;
4138: idx=6;
4139: idx=7;
4140: idx=8;
4141: idx=9;
4142: idx=10;
4143: idx=11;
4176: idx=12;
4177: idx=13;
4178: idx=14;
4179: idx=15;
4180: idx=16;
4181: idx=17;
4182: idx=18;
4183: idx=19;
4152: idx=20;
4160: idx=21;
4161: idx=22;
4162: idx=23;
4163: idx=24;
4164: idx=25;
4165: idx=26;
4166: idx=27;
4167: idx=28;
4168: idx=29;
4169: idx=30;
4170: idx=31;
4171: idx=32;
4172: idx=33;
4173: idx=34;
4174: idx=35;
4175: idx=36;
4184: idx=37;
4192: idx=38;
4193: idx=39;
4194: idx=40;
4195: idx=41;
4196: idx=42;
4197: idx=43;
4198: idx=44;
4199: idx=45;
4208: idx=46;
4209: idx=47;
4210: idx=48;
4211: idx=49;
4212: idx=50;
4213: idx=51;
4214: idx=52;
4215: idx=53;
4224: idx=54;
4225: idx=55;
4226: idx=56;
4227: idx=57;
4228: idx=58;
4229: idx=59;
4230: idx=60;
4231: idx=61;
4240: idx=62;
4241: idx=63;
4242: idx=64;
4243: idx=65;
4244: idx=66;
4245: idx=67;
4246: idx=68;
4247: idx=69;
4256: idx=70;
4257: idx=71;
4258: idx=72;
4259: idx=73;
4260: idx=74;
4261: idx=75;
4262: idx=76;
4263: idx=77;
4272: idx=78;
4273: idx=79;
4274: idx=80;
4275: idx=81;
4276: idx=82;
4277: idx=83;
4278: idx=84;
4279: idx=85;
4288: idx=86;
4289: idx=87;
4290: idx=88;
4291: idx=89;
4292: idx=90;
4293: idx=91;
4294: idx=92;
4295: idx=93;
4304: idx=94;
4305: idx=95;
4306: idx=96;
4307: idx=97;
4308: idx=98;
4309: idx=99;
4310: idx=100;
4311: idx=101;
4320: idx=102;
4321: idx=103;
4322: idx=104;
4323: idx=105;
4324: idx=106;
4325: idx=107;
4326: idx=108;
4327: idx=109;
4336: idx=110;
4337: idx=111;
4338: idx=112;
4339: idx=113;
4340: idx=114;
4341: idx=115;
4342: idx=116;
4343: idx=117;
4352: idx=118;
4353: idx=119;
4354: idx=120;
4355: idx=121;
4356: idx=122;
4357: idx=123;
4358: idx=124;
4359: idx=125;
4368: idx=126;
4369: idx=127;
4370: idx=128;
4371: idx=129;
4372: idx=130;
4373: idx=131;
4374: idx=132;
4375: idx=133;
4384: idx=134;
4385: idx=135;
4386: idx=136;
4387: idx=137;
4388: idx=138;
4389: idx=139;
4390: idx=140;
4391: idx=141;
4400: idx=142;
4401: idx=143;
4402: idx=144;
4403: idx=145;
4404: idx=146;
4405: idx=147;
4406: idx=148;
4407: idx=149;
4416: idx=150;
4417: idx=151;
4418: idx=152;
4419: idx=153;
4420: idx=154;
4421: idx=155;
4422: idx=156;
4423: idx=157;
4432: idx=158;
4433: idx=159;
4434: idx=160;
4435: idx=161;
4436: idx=162;
4437: idx=163;
4438: idx=164;
4439: idx=165;
4448: idx=166;
4449: idx=167;
4450: idx=168;
4451: idx=169;
4452: idx=170;
4453: idx=171;
4454: idx=172;
4455: idx=173;
4464: idx=174;
4465: idx=175;
4466: idx=176;
4467: idx=177;
4468: idx=178;
4469: idx=179;
4470: idx=180;
4471: idx=181;
4480: idx=182;
4481: idx=183;
4482: idx=184;
4483: idx=185;
4484: idx=186;
4485: idx=187;
4486: idx=188;
4487: idx=189;
4496: idx=190;
4497: idx=191;
4498: idx=192;
4499: idx=193;
4500: idx=194;
4501: idx=195;
4502: idx=196;
4503: idx=197;
4512: idx=198;
4513: idx=199;
4514: idx=200;
4515: idx=201;
4516: idx=202;
4517: idx=203;
4518: idx=204;
4519: idx=205;
4528: idx=206;
default:$fatal(1,"unexpected sector %d",lba);


                            endcase
                            resp[2]=255; resp[3]=255; resp[4]=254; n=519;
                            for(k=0;k<514;k=k+1) resp[5+k]=image[514*idx+k];
                            if(corrupt) resp[518]=resp[518]^1;
                            k=0;
                        end
                        default: $fatal(1,"unexpected cmd %d",cmdno);
                    endcase
                end
            end
        end
    end
    always @(negedge sck) begin
        b=(cs_n || n==0) ? 8'hff : resp[p];
        miso=b[7-bits];
    end
endmodule

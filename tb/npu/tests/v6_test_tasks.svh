// Directed V6 P-scan fixture: seed the PE PSUM storage that feeds the
// real batch/lane read mux. Do NOT force post_psum or the post selectors.
// Each spatial position and OC lane has a unique, non-saturating PSUM value:
// expected(P,OC) = P*3 + OC, P=0..31, OC=0..7.
// This intentionally bypasses MAC, since V6 tests Requant selection.
    task tb_seed_v6_pe_psum_pattern;
        begin
            dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[0] = 32'sd0;
            dut.u_pe_array.g_pe_row[0].g_pe_col[1].u_pe.psum[0] = 32'sd1;
            dut.u_pe_array.g_pe_row[0].g_pe_col[2].u_pe.psum[0] = 32'sd2;
            dut.u_pe_array.g_pe_row[0].g_pe_col[3].u_pe.psum[0] = 32'sd3;
            dut.u_pe_array.g_pe_row[0].g_pe_col[4].u_pe.psum[0] = 32'sd4;
            dut.u_pe_array.g_pe_row[0].g_pe_col[5].u_pe.psum[0] = 32'sd5;
            dut.u_pe_array.g_pe_row[0].g_pe_col[6].u_pe.psum[0] = 32'sd6;
            dut.u_pe_array.g_pe_row[0].g_pe_col[7].u_pe.psum[0] = 32'sd7;
            dut.u_pe_array.g_pe_row[1].g_pe_col[0].u_pe.psum[0] = 32'sd3;
            dut.u_pe_array.g_pe_row[1].g_pe_col[1].u_pe.psum[0] = 32'sd4;
            dut.u_pe_array.g_pe_row[1].g_pe_col[2].u_pe.psum[0] = 32'sd5;
            dut.u_pe_array.g_pe_row[1].g_pe_col[3].u_pe.psum[0] = 32'sd6;
            dut.u_pe_array.g_pe_row[1].g_pe_col[4].u_pe.psum[0] = 32'sd7;
            dut.u_pe_array.g_pe_row[1].g_pe_col[5].u_pe.psum[0] = 32'sd8;
            dut.u_pe_array.g_pe_row[1].g_pe_col[6].u_pe.psum[0] = 32'sd9;
            dut.u_pe_array.g_pe_row[1].g_pe_col[7].u_pe.psum[0] = 32'sd10;
            dut.u_pe_array.g_pe_row[2].g_pe_col[0].u_pe.psum[0] = 32'sd6;
            dut.u_pe_array.g_pe_row[2].g_pe_col[1].u_pe.psum[0] = 32'sd7;
            dut.u_pe_array.g_pe_row[2].g_pe_col[2].u_pe.psum[0] = 32'sd8;
            dut.u_pe_array.g_pe_row[2].g_pe_col[3].u_pe.psum[0] = 32'sd9;
            dut.u_pe_array.g_pe_row[2].g_pe_col[4].u_pe.psum[0] = 32'sd10;
            dut.u_pe_array.g_pe_row[2].g_pe_col[5].u_pe.psum[0] = 32'sd11;
            dut.u_pe_array.g_pe_row[2].g_pe_col[6].u_pe.psum[0] = 32'sd12;
            dut.u_pe_array.g_pe_row[2].g_pe_col[7].u_pe.psum[0] = 32'sd13;
            dut.u_pe_array.g_pe_row[3].g_pe_col[0].u_pe.psum[0] = 32'sd9;
            dut.u_pe_array.g_pe_row[3].g_pe_col[1].u_pe.psum[0] = 32'sd10;
            dut.u_pe_array.g_pe_row[3].g_pe_col[2].u_pe.psum[0] = 32'sd11;
            dut.u_pe_array.g_pe_row[3].g_pe_col[3].u_pe.psum[0] = 32'sd12;
            dut.u_pe_array.g_pe_row[3].g_pe_col[4].u_pe.psum[0] = 32'sd13;
            dut.u_pe_array.g_pe_row[3].g_pe_col[5].u_pe.psum[0] = 32'sd14;
            dut.u_pe_array.g_pe_row[3].g_pe_col[6].u_pe.psum[0] = 32'sd15;
            dut.u_pe_array.g_pe_row[3].g_pe_col[7].u_pe.psum[0] = 32'sd16;
            dut.u_pe_array.g_pe_row[4].g_pe_col[0].u_pe.psum[0] = 32'sd12;
            dut.u_pe_array.g_pe_row[4].g_pe_col[1].u_pe.psum[0] = 32'sd13;
            dut.u_pe_array.g_pe_row[4].g_pe_col[2].u_pe.psum[0] = 32'sd14;
            dut.u_pe_array.g_pe_row[4].g_pe_col[3].u_pe.psum[0] = 32'sd15;
            dut.u_pe_array.g_pe_row[4].g_pe_col[4].u_pe.psum[0] = 32'sd16;
            dut.u_pe_array.g_pe_row[4].g_pe_col[5].u_pe.psum[0] = 32'sd17;
            dut.u_pe_array.g_pe_row[4].g_pe_col[6].u_pe.psum[0] = 32'sd18;
            dut.u_pe_array.g_pe_row[4].g_pe_col[7].u_pe.psum[0] = 32'sd19;
            dut.u_pe_array.g_pe_row[5].g_pe_col[0].u_pe.psum[0] = 32'sd15;
            dut.u_pe_array.g_pe_row[5].g_pe_col[1].u_pe.psum[0] = 32'sd16;
            dut.u_pe_array.g_pe_row[5].g_pe_col[2].u_pe.psum[0] = 32'sd17;
            dut.u_pe_array.g_pe_row[5].g_pe_col[3].u_pe.psum[0] = 32'sd18;
            dut.u_pe_array.g_pe_row[5].g_pe_col[4].u_pe.psum[0] = 32'sd19;
            dut.u_pe_array.g_pe_row[5].g_pe_col[5].u_pe.psum[0] = 32'sd20;
            dut.u_pe_array.g_pe_row[5].g_pe_col[6].u_pe.psum[0] = 32'sd21;
            dut.u_pe_array.g_pe_row[5].g_pe_col[7].u_pe.psum[0] = 32'sd22;
            dut.u_pe_array.g_pe_row[6].g_pe_col[0].u_pe.psum[0] = 32'sd18;
            dut.u_pe_array.g_pe_row[6].g_pe_col[1].u_pe.psum[0] = 32'sd19;
            dut.u_pe_array.g_pe_row[6].g_pe_col[2].u_pe.psum[0] = 32'sd20;
            dut.u_pe_array.g_pe_row[6].g_pe_col[3].u_pe.psum[0] = 32'sd21;
            dut.u_pe_array.g_pe_row[6].g_pe_col[4].u_pe.psum[0] = 32'sd22;
            dut.u_pe_array.g_pe_row[6].g_pe_col[5].u_pe.psum[0] = 32'sd23;
            dut.u_pe_array.g_pe_row[6].g_pe_col[6].u_pe.psum[0] = 32'sd24;
            dut.u_pe_array.g_pe_row[6].g_pe_col[7].u_pe.psum[0] = 32'sd25;
            dut.u_pe_array.g_pe_row[7].g_pe_col[0].u_pe.psum[0] = 32'sd21;
            dut.u_pe_array.g_pe_row[7].g_pe_col[1].u_pe.psum[0] = 32'sd22;
            dut.u_pe_array.g_pe_row[7].g_pe_col[2].u_pe.psum[0] = 32'sd23;
            dut.u_pe_array.g_pe_row[7].g_pe_col[3].u_pe.psum[0] = 32'sd24;
            dut.u_pe_array.g_pe_row[7].g_pe_col[4].u_pe.psum[0] = 32'sd25;
            dut.u_pe_array.g_pe_row[7].g_pe_col[5].u_pe.psum[0] = 32'sd26;
            dut.u_pe_array.g_pe_row[7].g_pe_col[6].u_pe.psum[0] = 32'sd27;
            dut.u_pe_array.g_pe_row[7].g_pe_col[7].u_pe.psum[0] = 32'sd28;
            dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[1] = 32'sd24;
            dut.u_pe_array.g_pe_row[0].g_pe_col[1].u_pe.psum[1] = 32'sd25;
            dut.u_pe_array.g_pe_row[0].g_pe_col[2].u_pe.psum[1] = 32'sd26;
            dut.u_pe_array.g_pe_row[0].g_pe_col[3].u_pe.psum[1] = 32'sd27;
            dut.u_pe_array.g_pe_row[0].g_pe_col[4].u_pe.psum[1] = 32'sd28;
            dut.u_pe_array.g_pe_row[0].g_pe_col[5].u_pe.psum[1] = 32'sd29;
            dut.u_pe_array.g_pe_row[0].g_pe_col[6].u_pe.psum[1] = 32'sd30;
            dut.u_pe_array.g_pe_row[0].g_pe_col[7].u_pe.psum[1] = 32'sd31;
            dut.u_pe_array.g_pe_row[1].g_pe_col[0].u_pe.psum[1] = 32'sd27;
            dut.u_pe_array.g_pe_row[1].g_pe_col[1].u_pe.psum[1] = 32'sd28;
            dut.u_pe_array.g_pe_row[1].g_pe_col[2].u_pe.psum[1] = 32'sd29;
            dut.u_pe_array.g_pe_row[1].g_pe_col[3].u_pe.psum[1] = 32'sd30;
            dut.u_pe_array.g_pe_row[1].g_pe_col[4].u_pe.psum[1] = 32'sd31;
            dut.u_pe_array.g_pe_row[1].g_pe_col[5].u_pe.psum[1] = 32'sd32;
            dut.u_pe_array.g_pe_row[1].g_pe_col[6].u_pe.psum[1] = 32'sd33;
            dut.u_pe_array.g_pe_row[1].g_pe_col[7].u_pe.psum[1] = 32'sd34;
            dut.u_pe_array.g_pe_row[2].g_pe_col[0].u_pe.psum[1] = 32'sd30;
            dut.u_pe_array.g_pe_row[2].g_pe_col[1].u_pe.psum[1] = 32'sd31;
            dut.u_pe_array.g_pe_row[2].g_pe_col[2].u_pe.psum[1] = 32'sd32;
            dut.u_pe_array.g_pe_row[2].g_pe_col[3].u_pe.psum[1] = 32'sd33;
            dut.u_pe_array.g_pe_row[2].g_pe_col[4].u_pe.psum[1] = 32'sd34;
            dut.u_pe_array.g_pe_row[2].g_pe_col[5].u_pe.psum[1] = 32'sd35;
            dut.u_pe_array.g_pe_row[2].g_pe_col[6].u_pe.psum[1] = 32'sd36;
            dut.u_pe_array.g_pe_row[2].g_pe_col[7].u_pe.psum[1] = 32'sd37;
            dut.u_pe_array.g_pe_row[3].g_pe_col[0].u_pe.psum[1] = 32'sd33;
            dut.u_pe_array.g_pe_row[3].g_pe_col[1].u_pe.psum[1] = 32'sd34;
            dut.u_pe_array.g_pe_row[3].g_pe_col[2].u_pe.psum[1] = 32'sd35;
            dut.u_pe_array.g_pe_row[3].g_pe_col[3].u_pe.psum[1] = 32'sd36;
            dut.u_pe_array.g_pe_row[3].g_pe_col[4].u_pe.psum[1] = 32'sd37;
            dut.u_pe_array.g_pe_row[3].g_pe_col[5].u_pe.psum[1] = 32'sd38;
            dut.u_pe_array.g_pe_row[3].g_pe_col[6].u_pe.psum[1] = 32'sd39;
            dut.u_pe_array.g_pe_row[3].g_pe_col[7].u_pe.psum[1] = 32'sd40;
            dut.u_pe_array.g_pe_row[4].g_pe_col[0].u_pe.psum[1] = 32'sd36;
            dut.u_pe_array.g_pe_row[4].g_pe_col[1].u_pe.psum[1] = 32'sd37;
            dut.u_pe_array.g_pe_row[4].g_pe_col[2].u_pe.psum[1] = 32'sd38;
            dut.u_pe_array.g_pe_row[4].g_pe_col[3].u_pe.psum[1] = 32'sd39;
            dut.u_pe_array.g_pe_row[4].g_pe_col[4].u_pe.psum[1] = 32'sd40;
            dut.u_pe_array.g_pe_row[4].g_pe_col[5].u_pe.psum[1] = 32'sd41;
            dut.u_pe_array.g_pe_row[4].g_pe_col[6].u_pe.psum[1] = 32'sd42;
            dut.u_pe_array.g_pe_row[4].g_pe_col[7].u_pe.psum[1] = 32'sd43;
            dut.u_pe_array.g_pe_row[5].g_pe_col[0].u_pe.psum[1] = 32'sd39;
            dut.u_pe_array.g_pe_row[5].g_pe_col[1].u_pe.psum[1] = 32'sd40;
            dut.u_pe_array.g_pe_row[5].g_pe_col[2].u_pe.psum[1] = 32'sd41;
            dut.u_pe_array.g_pe_row[5].g_pe_col[3].u_pe.psum[1] = 32'sd42;
            dut.u_pe_array.g_pe_row[5].g_pe_col[4].u_pe.psum[1] = 32'sd43;
            dut.u_pe_array.g_pe_row[5].g_pe_col[5].u_pe.psum[1] = 32'sd44;
            dut.u_pe_array.g_pe_row[5].g_pe_col[6].u_pe.psum[1] = 32'sd45;
            dut.u_pe_array.g_pe_row[5].g_pe_col[7].u_pe.psum[1] = 32'sd46;
            dut.u_pe_array.g_pe_row[6].g_pe_col[0].u_pe.psum[1] = 32'sd42;
            dut.u_pe_array.g_pe_row[6].g_pe_col[1].u_pe.psum[1] = 32'sd43;
            dut.u_pe_array.g_pe_row[6].g_pe_col[2].u_pe.psum[1] = 32'sd44;
            dut.u_pe_array.g_pe_row[6].g_pe_col[3].u_pe.psum[1] = 32'sd45;
            dut.u_pe_array.g_pe_row[6].g_pe_col[4].u_pe.psum[1] = 32'sd46;
            dut.u_pe_array.g_pe_row[6].g_pe_col[5].u_pe.psum[1] = 32'sd47;
            dut.u_pe_array.g_pe_row[6].g_pe_col[6].u_pe.psum[1] = 32'sd48;
            dut.u_pe_array.g_pe_row[6].g_pe_col[7].u_pe.psum[1] = 32'sd49;
            dut.u_pe_array.g_pe_row[7].g_pe_col[0].u_pe.psum[1] = 32'sd45;
            dut.u_pe_array.g_pe_row[7].g_pe_col[1].u_pe.psum[1] = 32'sd46;
            dut.u_pe_array.g_pe_row[7].g_pe_col[2].u_pe.psum[1] = 32'sd47;
            dut.u_pe_array.g_pe_row[7].g_pe_col[3].u_pe.psum[1] = 32'sd48;
            dut.u_pe_array.g_pe_row[7].g_pe_col[4].u_pe.psum[1] = 32'sd49;
            dut.u_pe_array.g_pe_row[7].g_pe_col[5].u_pe.psum[1] = 32'sd50;
            dut.u_pe_array.g_pe_row[7].g_pe_col[6].u_pe.psum[1] = 32'sd51;
            dut.u_pe_array.g_pe_row[7].g_pe_col[7].u_pe.psum[1] = 32'sd52;
            dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[2] = 32'sd48;
            dut.u_pe_array.g_pe_row[0].g_pe_col[1].u_pe.psum[2] = 32'sd49;
            dut.u_pe_array.g_pe_row[0].g_pe_col[2].u_pe.psum[2] = 32'sd50;
            dut.u_pe_array.g_pe_row[0].g_pe_col[3].u_pe.psum[2] = 32'sd51;
            dut.u_pe_array.g_pe_row[0].g_pe_col[4].u_pe.psum[2] = 32'sd52;
            dut.u_pe_array.g_pe_row[0].g_pe_col[5].u_pe.psum[2] = 32'sd53;
            dut.u_pe_array.g_pe_row[0].g_pe_col[6].u_pe.psum[2] = 32'sd54;
            dut.u_pe_array.g_pe_row[0].g_pe_col[7].u_pe.psum[2] = 32'sd55;
            dut.u_pe_array.g_pe_row[1].g_pe_col[0].u_pe.psum[2] = 32'sd51;
            dut.u_pe_array.g_pe_row[1].g_pe_col[1].u_pe.psum[2] = 32'sd52;
            dut.u_pe_array.g_pe_row[1].g_pe_col[2].u_pe.psum[2] = 32'sd53;
            dut.u_pe_array.g_pe_row[1].g_pe_col[3].u_pe.psum[2] = 32'sd54;
            dut.u_pe_array.g_pe_row[1].g_pe_col[4].u_pe.psum[2] = 32'sd55;
            dut.u_pe_array.g_pe_row[1].g_pe_col[5].u_pe.psum[2] = 32'sd56;
            dut.u_pe_array.g_pe_row[1].g_pe_col[6].u_pe.psum[2] = 32'sd57;
            dut.u_pe_array.g_pe_row[1].g_pe_col[7].u_pe.psum[2] = 32'sd58;
            dut.u_pe_array.g_pe_row[2].g_pe_col[0].u_pe.psum[2] = 32'sd54;
            dut.u_pe_array.g_pe_row[2].g_pe_col[1].u_pe.psum[2] = 32'sd55;
            dut.u_pe_array.g_pe_row[2].g_pe_col[2].u_pe.psum[2] = 32'sd56;
            dut.u_pe_array.g_pe_row[2].g_pe_col[3].u_pe.psum[2] = 32'sd57;
            dut.u_pe_array.g_pe_row[2].g_pe_col[4].u_pe.psum[2] = 32'sd58;
            dut.u_pe_array.g_pe_row[2].g_pe_col[5].u_pe.psum[2] = 32'sd59;
            dut.u_pe_array.g_pe_row[2].g_pe_col[6].u_pe.psum[2] = 32'sd60;
            dut.u_pe_array.g_pe_row[2].g_pe_col[7].u_pe.psum[2] = 32'sd61;
            dut.u_pe_array.g_pe_row[3].g_pe_col[0].u_pe.psum[2] = 32'sd57;
            dut.u_pe_array.g_pe_row[3].g_pe_col[1].u_pe.psum[2] = 32'sd58;
            dut.u_pe_array.g_pe_row[3].g_pe_col[2].u_pe.psum[2] = 32'sd59;
            dut.u_pe_array.g_pe_row[3].g_pe_col[3].u_pe.psum[2] = 32'sd60;
            dut.u_pe_array.g_pe_row[3].g_pe_col[4].u_pe.psum[2] = 32'sd61;
            dut.u_pe_array.g_pe_row[3].g_pe_col[5].u_pe.psum[2] = 32'sd62;
            dut.u_pe_array.g_pe_row[3].g_pe_col[6].u_pe.psum[2] = 32'sd63;
            dut.u_pe_array.g_pe_row[3].g_pe_col[7].u_pe.psum[2] = 32'sd64;
            dut.u_pe_array.g_pe_row[4].g_pe_col[0].u_pe.psum[2] = 32'sd60;
            dut.u_pe_array.g_pe_row[4].g_pe_col[1].u_pe.psum[2] = 32'sd61;
            dut.u_pe_array.g_pe_row[4].g_pe_col[2].u_pe.psum[2] = 32'sd62;
            dut.u_pe_array.g_pe_row[4].g_pe_col[3].u_pe.psum[2] = 32'sd63;
            dut.u_pe_array.g_pe_row[4].g_pe_col[4].u_pe.psum[2] = 32'sd64;
            dut.u_pe_array.g_pe_row[4].g_pe_col[5].u_pe.psum[2] = 32'sd65;
            dut.u_pe_array.g_pe_row[4].g_pe_col[6].u_pe.psum[2] = 32'sd66;
            dut.u_pe_array.g_pe_row[4].g_pe_col[7].u_pe.psum[2] = 32'sd67;
            dut.u_pe_array.g_pe_row[5].g_pe_col[0].u_pe.psum[2] = 32'sd63;
            dut.u_pe_array.g_pe_row[5].g_pe_col[1].u_pe.psum[2] = 32'sd64;
            dut.u_pe_array.g_pe_row[5].g_pe_col[2].u_pe.psum[2] = 32'sd65;
            dut.u_pe_array.g_pe_row[5].g_pe_col[3].u_pe.psum[2] = 32'sd66;
            dut.u_pe_array.g_pe_row[5].g_pe_col[4].u_pe.psum[2] = 32'sd67;
            dut.u_pe_array.g_pe_row[5].g_pe_col[5].u_pe.psum[2] = 32'sd68;
            dut.u_pe_array.g_pe_row[5].g_pe_col[6].u_pe.psum[2] = 32'sd69;
            dut.u_pe_array.g_pe_row[5].g_pe_col[7].u_pe.psum[2] = 32'sd70;
            dut.u_pe_array.g_pe_row[6].g_pe_col[0].u_pe.psum[2] = 32'sd66;
            dut.u_pe_array.g_pe_row[6].g_pe_col[1].u_pe.psum[2] = 32'sd67;
            dut.u_pe_array.g_pe_row[6].g_pe_col[2].u_pe.psum[2] = 32'sd68;
            dut.u_pe_array.g_pe_row[6].g_pe_col[3].u_pe.psum[2] = 32'sd69;
            dut.u_pe_array.g_pe_row[6].g_pe_col[4].u_pe.psum[2] = 32'sd70;
            dut.u_pe_array.g_pe_row[6].g_pe_col[5].u_pe.psum[2] = 32'sd71;
            dut.u_pe_array.g_pe_row[6].g_pe_col[6].u_pe.psum[2] = 32'sd72;
            dut.u_pe_array.g_pe_row[6].g_pe_col[7].u_pe.psum[2] = 32'sd73;
            dut.u_pe_array.g_pe_row[7].g_pe_col[0].u_pe.psum[2] = 32'sd69;
            dut.u_pe_array.g_pe_row[7].g_pe_col[1].u_pe.psum[2] = 32'sd70;
            dut.u_pe_array.g_pe_row[7].g_pe_col[2].u_pe.psum[2] = 32'sd71;
            dut.u_pe_array.g_pe_row[7].g_pe_col[3].u_pe.psum[2] = 32'sd72;
            dut.u_pe_array.g_pe_row[7].g_pe_col[4].u_pe.psum[2] = 32'sd73;
            dut.u_pe_array.g_pe_row[7].g_pe_col[5].u_pe.psum[2] = 32'sd74;
            dut.u_pe_array.g_pe_row[7].g_pe_col[6].u_pe.psum[2] = 32'sd75;
            dut.u_pe_array.g_pe_row[7].g_pe_col[7].u_pe.psum[2] = 32'sd76;
            dut.u_pe_array.g_pe_row[0].g_pe_col[0].u_pe.psum[3] = 32'sd72;
            dut.u_pe_array.g_pe_row[0].g_pe_col[1].u_pe.psum[3] = 32'sd73;
            dut.u_pe_array.g_pe_row[0].g_pe_col[2].u_pe.psum[3] = 32'sd74;
            dut.u_pe_array.g_pe_row[0].g_pe_col[3].u_pe.psum[3] = 32'sd75;
            dut.u_pe_array.g_pe_row[0].g_pe_col[4].u_pe.psum[3] = 32'sd76;
            dut.u_pe_array.g_pe_row[0].g_pe_col[5].u_pe.psum[3] = 32'sd77;
            dut.u_pe_array.g_pe_row[0].g_pe_col[6].u_pe.psum[3] = 32'sd78;
            dut.u_pe_array.g_pe_row[0].g_pe_col[7].u_pe.psum[3] = 32'sd79;
            dut.u_pe_array.g_pe_row[1].g_pe_col[0].u_pe.psum[3] = 32'sd75;
            dut.u_pe_array.g_pe_row[1].g_pe_col[1].u_pe.psum[3] = 32'sd76;
            dut.u_pe_array.g_pe_row[1].g_pe_col[2].u_pe.psum[3] = 32'sd77;
            dut.u_pe_array.g_pe_row[1].g_pe_col[3].u_pe.psum[3] = 32'sd78;
            dut.u_pe_array.g_pe_row[1].g_pe_col[4].u_pe.psum[3] = 32'sd79;
            dut.u_pe_array.g_pe_row[1].g_pe_col[5].u_pe.psum[3] = 32'sd80;
            dut.u_pe_array.g_pe_row[1].g_pe_col[6].u_pe.psum[3] = 32'sd81;
            dut.u_pe_array.g_pe_row[1].g_pe_col[7].u_pe.psum[3] = 32'sd82;
            dut.u_pe_array.g_pe_row[2].g_pe_col[0].u_pe.psum[3] = 32'sd78;
            dut.u_pe_array.g_pe_row[2].g_pe_col[1].u_pe.psum[3] = 32'sd79;
            dut.u_pe_array.g_pe_row[2].g_pe_col[2].u_pe.psum[3] = 32'sd80;
            dut.u_pe_array.g_pe_row[2].g_pe_col[3].u_pe.psum[3] = 32'sd81;
            dut.u_pe_array.g_pe_row[2].g_pe_col[4].u_pe.psum[3] = 32'sd82;
            dut.u_pe_array.g_pe_row[2].g_pe_col[5].u_pe.psum[3] = 32'sd83;
            dut.u_pe_array.g_pe_row[2].g_pe_col[6].u_pe.psum[3] = 32'sd84;
            dut.u_pe_array.g_pe_row[2].g_pe_col[7].u_pe.psum[3] = 32'sd85;
            dut.u_pe_array.g_pe_row[3].g_pe_col[0].u_pe.psum[3] = 32'sd81;
            dut.u_pe_array.g_pe_row[3].g_pe_col[1].u_pe.psum[3] = 32'sd82;
            dut.u_pe_array.g_pe_row[3].g_pe_col[2].u_pe.psum[3] = 32'sd83;
            dut.u_pe_array.g_pe_row[3].g_pe_col[3].u_pe.psum[3] = 32'sd84;
            dut.u_pe_array.g_pe_row[3].g_pe_col[4].u_pe.psum[3] = 32'sd85;
            dut.u_pe_array.g_pe_row[3].g_pe_col[5].u_pe.psum[3] = 32'sd86;
            dut.u_pe_array.g_pe_row[3].g_pe_col[6].u_pe.psum[3] = 32'sd87;
            dut.u_pe_array.g_pe_row[3].g_pe_col[7].u_pe.psum[3] = 32'sd88;
            dut.u_pe_array.g_pe_row[4].g_pe_col[0].u_pe.psum[3] = 32'sd84;
            dut.u_pe_array.g_pe_row[4].g_pe_col[1].u_pe.psum[3] = 32'sd85;
            dut.u_pe_array.g_pe_row[4].g_pe_col[2].u_pe.psum[3] = 32'sd86;
            dut.u_pe_array.g_pe_row[4].g_pe_col[3].u_pe.psum[3] = 32'sd87;
            dut.u_pe_array.g_pe_row[4].g_pe_col[4].u_pe.psum[3] = 32'sd88;
            dut.u_pe_array.g_pe_row[4].g_pe_col[5].u_pe.psum[3] = 32'sd89;
            dut.u_pe_array.g_pe_row[4].g_pe_col[6].u_pe.psum[3] = 32'sd90;
            dut.u_pe_array.g_pe_row[4].g_pe_col[7].u_pe.psum[3] = 32'sd91;
            dut.u_pe_array.g_pe_row[5].g_pe_col[0].u_pe.psum[3] = 32'sd87;
            dut.u_pe_array.g_pe_row[5].g_pe_col[1].u_pe.psum[3] = 32'sd88;
            dut.u_pe_array.g_pe_row[5].g_pe_col[2].u_pe.psum[3] = 32'sd89;
            dut.u_pe_array.g_pe_row[5].g_pe_col[3].u_pe.psum[3] = 32'sd90;
            dut.u_pe_array.g_pe_row[5].g_pe_col[4].u_pe.psum[3] = 32'sd91;
            dut.u_pe_array.g_pe_row[5].g_pe_col[5].u_pe.psum[3] = 32'sd92;
            dut.u_pe_array.g_pe_row[5].g_pe_col[6].u_pe.psum[3] = 32'sd93;
            dut.u_pe_array.g_pe_row[5].g_pe_col[7].u_pe.psum[3] = 32'sd94;
            dut.u_pe_array.g_pe_row[6].g_pe_col[0].u_pe.psum[3] = 32'sd90;
            dut.u_pe_array.g_pe_row[6].g_pe_col[1].u_pe.psum[3] = 32'sd91;
            dut.u_pe_array.g_pe_row[6].g_pe_col[2].u_pe.psum[3] = 32'sd92;
            dut.u_pe_array.g_pe_row[6].g_pe_col[3].u_pe.psum[3] = 32'sd93;
            dut.u_pe_array.g_pe_row[6].g_pe_col[4].u_pe.psum[3] = 32'sd94;
            dut.u_pe_array.g_pe_row[6].g_pe_col[5].u_pe.psum[3] = 32'sd95;
            dut.u_pe_array.g_pe_row[6].g_pe_col[6].u_pe.psum[3] = 32'sd96;
            dut.u_pe_array.g_pe_row[6].g_pe_col[7].u_pe.psum[3] = 32'sd97;
            dut.u_pe_array.g_pe_row[7].g_pe_col[0].u_pe.psum[3] = 32'sd93;
            dut.u_pe_array.g_pe_row[7].g_pe_col[1].u_pe.psum[3] = 32'sd94;
            dut.u_pe_array.g_pe_row[7].g_pe_col[2].u_pe.psum[3] = 32'sd95;
            dut.u_pe_array.g_pe_row[7].g_pe_col[3].u_pe.psum[3] = 32'sd96;
            dut.u_pe_array.g_pe_row[7].g_pe_col[4].u_pe.psum[3] = 32'sd97;
            dut.u_pe_array.g_pe_row[7].g_pe_col[5].u_pe.psum[3] = 32'sd98;
            dut.u_pe_array.g_pe_row[7].g_pe_col[6].u_pe.psum[3] = 32'sd99;
            dut.u_pe_array.g_pe_row[7].g_pe_col[7].u_pe.psum[3] = 32'sd100;
        end
    endtask

// V6 Postprocess / Requant / Store testcases
    task run_v6_case(input integer idx, input string test_id);
        integer pcount;
        integer p;
        integer expected;
        logic signed [31:0] ps;
        logic signed [31:0] bi;
        logic signed [31:0] mul_v;
        logic [5:0] shift_v;
        logic [7:0] mask_v;
        begin
            $display("[TEST][%s] Postprocess / Requant / Store", test_id);
            tb_reset_clean();

            // V6.39 must first exercise the REAL Requant P-tail scan below,
            // then separately validate Store of exactly five entries.
            // The other three cases test only the Store Worker address path.
            // Directed Store Worker tests. Pre-seed OBUF with TB-owned data
            // and drive a legal Store context. Neither Input Load nor PE MAC
            // nor full convolution Golden participates in PASS/FAIL.
            if (idx >= 40 && idx <= 42) begin
                if (idx == 40) begin
                    // Multi-row output: two independently-addressed bursts.
                    check_store_tile_directed(4,8,2,1,2,4,0,1'b0,8'hFF,
                                              32'h0000_9000,{test_id,".multi_row"});
                end else if (idx == 41) begin
                    // Two spatial tiles with distinct source positions; each
                    // call derives AWADDR from its own tile snapshot.
                    check_store_tile_directed(4,8,0,0,2,4,0,1'b0,8'hFF,
                                              32'h0000_9000,{test_id,".tile0"});
                    check_store_tile_directed(4,8,2,4,2,4,0,1'b1,8'hFF,
                                              32'h0000_9000,{test_id,".tile1"});
                end else begin
                    // Different OC block must stride by output_h*output_w*8;
                    // independent physical OBUF sets are used as the source.
                    check_store_tile_directed(2,4,0,0,2,4,0,1'b0,8'hFF,
                                              32'h0000_9000,{test_id,".OC0"});
                    check_store_tile_directed(2,4,0,0,2,4,8,1'b1,8'hFF,
                                              32'h0000_9000,{test_id,".OC8"});
                end
                finish_test(test_id);
                disable run_v6_case;
            end

            ps = 32'sd37;
            bi = 32'sd0;
            mul_v = 32'sd1;
            shift_v = 0;
            pcount = 1;
            mask_v = 8'hFF;

            case (idx)
                1: begin ps=0; bi=0; end
                2: begin ps=20; bi=7; end
                3: begin ps=20; bi=-7; end
                4: begin ps=7; mul_v=1; shift_v=0; end
                5: begin ps=37; mul_v=0; end
                6: begin ps=7; mul_v=-2; end
                7: begin ps=7; shift_v=0; end
                8: begin ps=7; shift_v=2; end
                9: begin ps=7; shift_v=6; end
                10: begin ps=1; shift_v=2; end
                11: begin ps=2; shift_v=2; end
                12: begin ps=3; shift_v=2; end
                13: begin ps=-1; shift_v=2; end
                14: begin ps=-2; shift_v=2; end
                15: begin ps=-3; shift_v=2; end
                16: ps=126;
                17: ps=127;
                18: ps=128;
                19: ps=10000;
                20: ps=-127;
                21: ps=-128;
                22: ps=-129;
                23: ps=-10000;
                24: pcount=1;
                25: pcount=8;
                26: pcount=9;
                27: pcount=32;
                28: pcount=17;
                29: mask_v=8'h0F;
                30: pcount=3;
                31: mask_v=8'h01;
                32: mask_v=8'h03;
                33: mask_v=8'h07;
                34: mask_v=8'h0F;
                35: mask_v=8'h1F;
                36: mask_v=8'h3F;
                37: mask_v=8'h7F;
                38: mask_v=8'hFF;
                39: pcount=5;
                default: ;
            endcase

            force dut.current_p_tile_h = 16'd1;
            force dut.current_p_tile_w = pcount;
            force dut.postprocess_obuf_bank = 1'b0;
            force dut.oc_valid_mask = mask_v;
            force dut.run_requant_mul = mul_v;
            force dut.run_requant_shift = shift_v;
            if (idx >= 24 && idx <= 28) begin
                // Seed actual PE register bank; Requant must select P itself.
                tb_seed_v6_pe_psum_pattern();
            end else begin
                force dut.post_psum[0] = ps; force dut.post_psum[1] = ps;
                force dut.post_psum[2] = ps; force dut.post_psum[3] = ps;
                force dut.post_psum[4] = ps; force dut.post_psum[5] = ps;
                force dut.post_psum[6] = ps; force dut.post_psum[7] = ps;
            end
            force dut.bias_data[0] = bi; force dut.bias_data[1] = bi;
            force dut.bias_data[2] = bi; force dut.bias_data[3] = bi;
            force dut.bias_data[4] = bi; force dut.bias_data[5] = bi;
            force dut.bias_data[6] = bi; force dut.bias_data[7] = bi;

            force dut.postprocess_start = 1'b1;
            @(posedge clk); #1;
            force dut.postprocess_start = 1'b0;

            expected = tb_requant_ref(ps,bi,mul_v,shift_v);
            p = 0;
            for (integer timeout_i=0; timeout_i<200; timeout_i=timeout_i+1) begin
                @(negedge clk);
                if (dut.obuf_we) begin
                    check32(dut.obuf_waddr, p, $sformatf("%s.OBUF_addr%0d",test_id,p));
                    check1(dut.obuf_wbank, 1'b0, $sformatf("%s.OBUF_bank%0d",test_id,p));

                    for (integer lane_i=0; lane_i<8; lane_i=lane_i+1) begin
                        if (idx >= 24 && idx <= 28) begin
                            check32(dut.post_psum[lane_i],p*3+lane_i,
                                    $sformatf("%s.P%0d.OC%0d.PSUM_mux",
                                              test_id,p,lane_i));
                            check32({24'd0,dut.obuf_wdata[lane_i*8 +: 8]},
                                    {24'd0,tb_requant_ref(p*3+lane_i,bi,mul_v,shift_v)},
                                    $sformatf("%s.P%0d.OC%0d.requant",
                                              test_id,p,lane_i));
                        end else begin
                            check32({24'd0,dut.obuf_wdata[lane_i*8 +: 8]},
                                    mask_v[lane_i] ? (expected & 8'hFF) : 8'h00,
                                    $sformatf("%s.P%0d.OC%0d",test_id,p,lane_i));
                        end
                    end

                    if (idx >= 24 && idx <= 28) begin
                        check32({30'd0,dut.post_p_batch_idx}, p >> 3,
                                $sformatf("%s.P%0d.batch",test_id,p));
                        check32({29'd0,dut.post_p_lane}, p & 7,
                                $sformatf("%s.P%0d.lane",test_id,p));
                    end

                    // Completion is legal only with the final OBUF write.
                    if (p == pcount-1)
                        check1(dut.postprocess_done, 1'b1,
                               {test_id,".done_on_final_write"});
                    else
                        check1(dut.postprocess_done, 1'b0,
                               $sformatf("%s.no_early_done_P%0d",test_id,p));
                    p = p + 1;
                end else begin
                    check1(dut.postprocess_done, 1'b0,
                           {test_id,".no_done_without_write"});
                end
                if (p == pcount) break;
            end

            check32(p, pcount, {test_id,".exact_obuffer_write_count"});

            // No extra entry may appear after the declared P count; this is
            // the primary check for V6.39 and a useful guard for every scan.
            repeat (4) begin
                @(negedge clk);
                check1(dut.obuf_we, 1'b0, {test_id,".no_extra_obuf_write"});
            end

            // V6.31-V6.38 must verify the actual Store byte strobes and
            // memory effect, not only the zero-filled OBUF tail lanes.
            if (idx >= 31 && idx <= 38) begin
                release dut.postprocess_obuf_bank;
                check_one_entry_store(mask_v, 32'h0000_A000 + ((idx-31)*32'h20),
                                      1'b0, {test_id,".store_tail"});
                force dut.postprocess_obuf_bank = 1'b0;
            end
            release dut.current_p_tile_h; release dut.current_p_tile_w;
            release dut.postprocess_obuf_bank; release dut.oc_valid_mask;
            release dut.run_requant_mul; release dut.run_requant_shift;
            if (!(idx >= 24 && idx <= 28)) begin
                release dut.post_psum[0]; release dut.post_psum[1];
                release dut.post_psum[2]; release dut.post_psum[3];
                release dut.post_psum[4]; release dut.post_psum[5];
                release dut.post_psum[6]; release dut.post_psum[7];
            end
            release dut.bias_data[0]; release dut.bias_data[1];
            release dut.bias_data[2]; release dut.bias_data[3];
            release dut.bias_data[4]; release dut.bias_data[5];
            release dut.bias_data[6]; release dut.bias_data[7];
            release dut.postprocess_start;

            if (idx == 39) begin
                // Requant P-tail was checked directly (including exactly 5
                // OBUF writes). Now isolate the Store worker and require exactly
                // 10 physical W beats with no phantom P5..P7 writes.
                check_store_tile_directed(1,5,0,0,1,5,0,1'b0,8'hFF,
                                          32'h0000_9000,{test_id,".P_tail_store"});
            end

            // No end-to-end convolution here: P-scan PASS is determined by
            // actual post selectors, PE PSUM mux data and Requant OBUF output.
            finish_test(test_id);
        end
    endtask

    // ------------------------------------------------------------
    // V7/V8: Real end-to-end convolution through MMIO, Memory Engine,
    // Buffers, Compute, Requant, Output Store and DSRAM readback.
    // Data pattern is deterministic and independently recomputed by Golden.
    // ------------------------------------------------------------
    task run_v6_1_bias_zero;
        run_v6_case(1, "V6.1");
    endtask

    task run_v6_2_positive_bias;
        run_v6_case(2, "V6.2");
    endtask

    task run_v6_3_negative_bias;
        run_v6_case(3, "V6.3");
    endtask

    task run_v6_4_mul_eq_1_shift_eq_0;
        run_v6_case(4, "V6.4");
    endtask

    task run_v6_5_mul_eq_0;
        run_v6_case(5, "V6.5");
    endtask

    task run_v6_6_negative_mul;
        run_v6_case(6, "V6.6");
    endtask

    task run_v6_7_shift_eq_0;
        run_v6_case(7, "V6.7");
    endtask

    task run_v6_8_small_shift;
        run_v6_case(8, "V6.8");
    endtask

    task run_v6_9_large_shift;
        run_v6_case(9, "V6.9");
    endtask

    task run_v6_10_positive_half;
        run_v6_case(10, "V6.10");
    endtask

    task run_v6_11_positive_exact_half;
        run_v6_case(11, "V6.11");
    endtask

    task run_v6_12_positive_half;
        run_v6_case(12, "V6.12");
    endtask

    task run_v6_13_negative_half;
        run_v6_case(13, "V6.13");
    endtask

    task run_v6_14_negative_exact_half;
        run_v6_case(14, "V6.14");
    endtask

    task run_v6_15_negative_half;
        run_v6_case(15, "V6.15");
    endtask

    task run_v6_16_126;
        run_v6_case(16, "V6.16");
    endtask

    task run_v6_17_127;
        run_v6_case(17, "V6.17");
    endtask

    task run_v6_18_128;
        run_v6_case(18, "V6.18");
    endtask

    task run_v6_19_large_positive;
        run_v6_case(19, "V6.19");
    endtask

    task run_v6_20_127;
        run_v6_case(20, "V6.20");
    endtask

    task run_v6_21_128;
        run_v6_case(21, "V6.21");
    endtask

    task run_v6_22_129;
        run_v6_case(22, "V6.22");
    endtask

    task run_v6_23_large_negative;
        run_v6_case(23, "V6.23");
    endtask

    task run_v6_24_p_eq_1_scan;
        run_v6_case(24, "V6.24");
    endtask

    task run_v6_25_p_eq_8_scan;
        run_v6_case(25, "V6.25");
    endtask

    task run_v6_26_p_eq_9_scan;
        run_v6_case(26, "V6.26");
    endtask

    task run_v6_27_p_eq_32_scan;
        run_v6_case(27, "V6.27");
    endtask

    task run_v6_28_p_idxtobatch_lane_mapping;
        run_v6_case(28, "V6.28");
    endtask

    task run_v6_29_invalid_oc_zero;
        run_v6_case(29, "V6.29");
    endtask

    task run_v6_30_final_write_eq_done;
        run_v6_case(30, "V6.30");
    endtask

    task run_v6_31_cout_tail_eq_1;
        run_v6_case(31, "V6.31");
    endtask

    task run_v6_32_cout_tail_eq_2;
        run_v6_case(32, "V6.32");
    endtask

    task run_v6_33_cout_tail_eq_3;
        run_v6_case(33, "V6.33");
    endtask

    task run_v6_34_cout_tail_eq_4;
        run_v6_case(34, "V6.34");
    endtask

    task run_v6_35_cout_tail_eq_5;
        run_v6_case(35, "V6.35");
    endtask

    task run_v6_36_cout_tail_eq_6;
        run_v6_case(36, "V6.36");
    endtask

    task run_v6_37_cout_tail_eq_7;
        run_v6_case(37, "V6.37");
    endtask

    task run_v6_38_cout_tail_eq_8;
        run_v6_case(38, "V6.38");
    endtask

    task run_v6_39_p_tail_no_extra_entry;
        run_v6_case(39, "V6.39");
    endtask

    task run_v6_40_multi_row_store;
        run_v6_case(40, "V6.40");
    endtask

    task run_v6_41_multi_p_tile_store_address;
        run_v6_case(41, "V6.41");
    endtask

    task run_v6_42_multi_oc_tile_store_address;
        run_v6_case(42, "V6.42");
    endtask


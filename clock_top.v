module clock_top #(
    parameter CLKS_PER_SEC = 100_000_000,   // 100 MHz clock = 1 second
    parameter CLKS_DEBOUNCE = 1_000_000     // 10 ms
)(
    input  wire        clk,
    input  wire        btnC, btnU, btnL, btnR, btnD,
    input  wire [15:0] sw,
    output wire [15:0] led,
    output reg  [6:0]  seg,
    output wire        dp,
    output wire [3:0]  an
);

    // one pulse per press of each button
    wire C_p, U_p, R_p, D_p;
    debounce #(CLKS_DEBOUNCE) dbC (clk, btnC, C_p);
    debounce #(CLKS_DEBOUNCE) dbU (clk, btnU, U_p);
    debounce #(CLKS_DEBOUNCE) dbR (clk, btnR, R_p);
    debounce #(CLKS_DEBOUNCE) dbD (clk, btnD, D_p);

    //ticks once a second
    reg [26:0] sec_count = 0;
    reg        tick = 0;                    // high for 1 clock cycle every second
    always @(posedge clk) begin
        if (sec_count == CLKS_PER_SEC - 1) begin
            sec_count <= 0;
            tick      <= 1;
        end else begin
            sec_count <= sec_count + 1;
            tick      <= 0;
        end
    end

    reg [25:0] free = 0;                    // used for display scanning and blinking
    always @(posedge clk) free <= free + 1;
    wire blink = free[25];

    // state machine code
    localparam CLOCK = 2'd0, STOPWATCH = 2'd1, TIMER = 2'd2;
    reg [1:0] state = CLOCK;

    always @(posedge clk) begin
        if (R_p) begin
            case (state)
                CLOCK:     state <= STOPWATCH;
                STOPWATCH: state <= TIMER;
                default:   state <= CLOCK;
            endcase
        end
    end

    // Three counters
    reg [4:0]  hours = 0;                   // clock: 0-23
    reg [5:0]  minutes = 0;                 // clock: 0-59
    reg [5:0]  seconds = 0;                 // clock: 0-59

    reg [12:0] sw_secs = 0;                 // stopwatch: 0-5999 seconds
    reg        sw_run = 0;

    reg [9:0]  t_left = 0;                  // timer: seconds left

    //  timer start value = minutes x 60 + seconds (from the switches)
    wire [5:0] set_sec = (sw[5:0] > 59) ? 6'd59 : sw[5:0];   // limit seconds to 59
    wire [9:0] preset  = sw[9:6] * 10'd60 + set_sec;
    reg        t_run = 0;
    reg        t_done = 0;                  // 1 = timer finished then flash LEDs

    always @(posedge clk) begin
        // once per second tick logic
        if (tick) begin
            // clock
            if (seconds == 59) begin
                seconds <= 0;
                if (minutes == 59) begin
                    minutes <= 0;
                    if (hours == 23) hours <= 0;
                    else             hours <= hours + 1;
                end else begin
                    minutes <= minutes + 1;
                end
            end else begin
                seconds <= seconds + 1;
            end

            // stopwatch
            if (sw_run) begin
                if (sw_secs == 5999) sw_secs <= 0;
                else                 sw_secs <= sw_secs + 1;
            end

            // timer
            if (t_run) begin
                if (t_left == 1) begin
                    t_left <= 0;
                    t_run  <= 0;
                    t_done <= 1;
                end else begin
                    t_left <= t_left - 1;
                end
            end
        end

        // button press logic
        if (state == CLOCK) begin
            if (U_p) begin
                if (hours == 23) hours <= 0;
                else             hours <= hours + 1;
            end
            if (D_p) begin
                if (minutes == 59) minutes <= 0;
                else               minutes <= minutes + 1;
            end
        end

        if (state == STOPWATCH) begin
            if (C_p) sw_run <= ~sw_run;
            if (D_p) begin
                sw_secs <= 0;
                sw_run  <= 0;
            end
        end

        if (state == TIMER) begin
            if (C_p) begin
                t_done <= 0;
                if (t_left != 0) t_run <= ~t_run;
            end
            if (D_p) begin
                t_left <= preset;
                t_run  <= 0;
                t_done <= 0;
            end
        end
    end

    // Choose 2 numbers to show, split it into 4 digits. 
    // Then divide: seconds / 60 gives minutes, seconds % 60 gives seconds left over, and /10 and %10 
    // split a number into digits
    wire [6:0] left_num  = (state == CLOCK)     ? hours :
                           (state == STOPWATCH) ? sw_secs / 60 :
                                                  t_left / 60;
    wire [6:0] right_num = (state == CLOCK)     ? minutes :
                           (state == STOPWATCH) ? sw_secs % 60 :
                                                  t_left % 60;

    wire [3:0] d3 = left_num  / 10;         // leftmost digit
    wire [3:0] d2 = left_num  % 10;
    wire [3:0] d1 = right_num / 10;
    wire [3:0] d0 = right_num % 10;         // rightmost digit

    // decimal point after the 2nd digit blinks in CLOCK mode once per second
    wire colon = (state == CLOCK) ? seconds[0] : 1'b1;

    // 7 segment display
    wire [1:0] sel = free[16:15];           // digit that is on

    wire [3:0] digit = (sel == 2'd0) ? d0 :
                       (sel == 2'd1) ? d1 :
                       (sel == 2'd2) ? d2 : d3;

    assign an = ~(4'b0001 << sel);          
    assign dp = ~((sel == 2'd2) && colon);  // setting decimal point ot active low

    always @(*) begin                     
        case (digit)                        
            4'd0: seg = ~7'b0111111;
            4'd1: seg = ~7'b0000110;
            4'd2: seg = ~7'b1011011;
            4'd3: seg = ~7'b1001111;
            4'd4: seg = ~7'b1100110;
            4'd5: seg = ~7'b1101101;
            4'd6: seg = ~7'b1111101;
            4'd7: seg = ~7'b0000111;
            4'd8: seg = ~7'b1111111;
            4'd9: seg = ~7'b1101111;
            default: seg = 7'b1111111;      // all off
        endcase
    end

    // LEDs
    wire running = (state == STOPWATCH && sw_run) || (state == TIMER && t_run);
    wire [2:0] mode_led = 3'b001 << state;

    assign led = (t_done && blink) ? 16'hFFFF : {12'b0, running, mode_led};

endmodule


// debounce for buttons
// two flip flops line the bottom up with the clock
// the button must stay changed for 10 ms before it samples
// pulse is high for one clock cycle each time the button is pressed
module debounce #(
    parameter LIMIT = 1_000_000
)(
    input  wire clk,
    input  wire btn,
    output reg  pulse = 0
);
    reg        s0 = 0, s1 = 0;
    reg        stable = 0;
    reg [19:0] count = 0;

    always @(posedge clk) begin
        s0    <= btn;
        s1    <= s0;
        pulse <= 0;

        if (s1 == stable) begin
            count <= 0;
        end else begin
            count <= count + 1;
            if (count == LIMIT - 1) begin
                stable <= s1;
                count  <= 0;
                if (s1) pulse <= 1;         // only on a press, not a release
            end
        end
    end
endmodule

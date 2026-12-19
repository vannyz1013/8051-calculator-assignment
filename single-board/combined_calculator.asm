;===============================================================================
; UGEA2633 MICROPROCESSOR & MICROCONTROLLER SYSTEM       June 2026 Session
; COMBINED SINGLE-BOARD CALCULATOR - v2 (Topic 1 + Topic 2 on one board)
;-------------------------------------------------------------------------------
; Target : AT89S52, 11.0592 MHz, MCU 8051 IDE assembler
; All data fits in the lower 128 bytes of internal RAM (00..7FH), the model
; taught in Topic 2, so no 8052-only upper-RAM addressing is used.
;
; Wiring ----------------------------------------------------------------------
; LCD D0..D7   P1.0..P1.7      LCD RS/RW/E   P3.5/P3.6/P3.7
; Keypad rows  P2.0..P2.3      columns       P2.4..P2.7
;
; The four indicator LEDs are ACTIVE HIGH: SETB turns one on, CLR turns it off.
;
; P3.0  RED    error: blinks three times ( - - - ) then stops
; P3.1  ORANGE password lockout: blinks once per second while you wait. Also
;              marks "computing", but that is far too brief to see
; P3.2  GREEN  success: lights for about one second after a correct result
; P3.3  BLUE   calculator on: lights at power-up and stays on
; P3.4  unused - there is no buzzer on this board
;
; P0 is not used at all. Nothing is wired to it and the program never writes
; to it, so no external pull-ups are needed anywhere on the board.
;
;===============================================================================
; KEYPAD MAP
;-------------------------------------------------------------------------------
;      +-----+-----+-----+-----+
;      |  1  |  2  |  3  |  A  |   A = ARITHMETIC menu   (+ - x / ^ % x2 sq 10^x)
;      +-----+-----+-----+-----+
;      |  4  |  5  |  6  |  B  |   B = LOGIC menu        (AND OR XOR NAND NOR
;      +-----+-----+-----+-----+                          XNOR NOT)
;      |  7  |  8  |  9  |  C  |   C = DISPLAY menu      (scroll / hex / bin /
;      +-----+-----+-----+-----+                          bin / dec / hex ...)
;      |  *  |  0  |  #  |  D  |   * = CLR one character  # = equals
;      +-----+-----+-----+-----+   D = Ans (recall the last answer)
;
; A menu (press A, then a number)
;   1 = +        2 = -        3 = x        4 = /        5 = x^y  (higher power)
;   6 = %  (mod) 7 = x2 (square)           8 = sqrt x   9 = 10^x (power of ten)
;   * = cancel
;
; B menu (press B, then a number) - 8-bit: both operands must be 0..255.
; Numbers are always TYPED to the full 16-bit range; it is this menu that
; refuses one that is too wide, and it says so straight away rather than
; waiting for '='.
;   1 = AND      2 = OR       3 = XOR      4 = NAND     5 = NOR
;   6 = XNOR     7 = NOT (unary, runs immediately)      * = cancel
;
; C menu (press C, then a number). The option list is one 85-character line
; scrolled through the 16-character window; * and D step it left and right,
; the same two keys that scroll a long answer. C closes the menu again.
;   1 = scroll MANUAL     2 = scroll AUTO
;   3 = binary          ) the three bases are ONE CHOICE, not three switches:
;   4 = decimal         ) the answer line shows the selected base and nothing
;   5 = hexadecimal     ) else, e.g. 136 alone, or h0088 alone, or
;                         b0000000010001000 alone.
;   Width and sign: an A-menu (arithmetic) answer is 16 bits, a B-menu (logic)
;   answer is 8 bits, and both are printed in TWO'S COMPLEMENT, so 18 - 50
;   reads hFFE0 / b1111111111100000 and NOT 12 reads hF3 / b11110011.
;   6 = lock the calculator now         7 = prank on/off (see below)
;   8 = start-up password on/off        C = exit
;   9 = ONE-LINE string screen          0 = TWO-LINE string screen
;
; C then 9 / C then 0 pick how many display lines the string screen uses. This
; is a real controller change, not just "leave line 2 blank": 9 sends the
; function set with N = 0 so the LCD genuinely becomes a one-line display, and
; 0 sends N = 1 for two lines. One line is the power-up default. Any key
; returns to the calculator, which always needs two lines and gets them back.
;
; There is no "scroll off": an answer longer than the screen has to be
; reachable somehow, so the only real choice is who moves the window.
;
; The PRANK (C then 7): an on/off switch. While it is ON, every completed sum
; shows the joke screen instead of the answer. It stays on until you switch it
; off again with C then 7. See CHECK_PRANK.
;
; An operator pressed on an EMPTY line:
;   + -       are read as a sign, so -12 still means minus twelve
;   x / % ^   and every logic operation chain from the last answer, exactly like
;             a scientific calculator turning a leading "x" into "Ans x"
;   x2 sqrt   become prefixes and wait for the number, so sqrt 2 # works
;   10^x NOT
;
; * (CLR)   deletes ONE character. Deleting an operator undoes it and gives the
;           first operand back. Pressing * on an empty line clears everything.
;           While a result is being scrolled MANUALLY, * scrolls left instead.
; #         evaluates the pending binary or prefix operation.
; D (Ans)   starts a fresh line and puts the previous result on it as "Ans", so
;           calculations can be chained. While a result is being scrolled
;           MANUALLY, D scrolls right instead.
;
;===============================================================================
; FEATURE MAP (assignment part 1)
;-------------------------------------------------------------------------------
; Topic 1 - Calculator (Input & Computing)
;   4 x 4 keypad input .................... GET_KEY / SCAN_ONCE / KEYMAP
;   Basic 1: + - x / with 16-bit results .. EVALUATE, MUL16_16, DIV16
;            operands 0..65535 ............ APPEND_DIGIT (ERR RANGE past 65535)
;   Basic 2: 8-bit AND / XOR / OR ......... EVALUATE (plus NAND NOR XNOR NOT)
;            operands 0..255 .............. IS_LOGIC_OP guards SET_BINARY,
;                                           ML_ROOM and DO_ANS; EVALUATE rechecks
;   Extra 1: error detection .............. ERR OVERFLOW / DIV0 / SYNTAX /
;                                           RANGE / 8-BIT ONLY / KEY
;   Extra 2: square and square root ....... DO_SQUARE, DO_SQRT, SQRT16
;   Extra 3: power of ten 10^x ............ DO_TENPOW
;   Extra 4: higher power x^y ............. EVALUATE (OP_POW)
;   Extra 5: modulus, NOT/NAND/NOR/XNOR, Ans chaining, DEC/HEX/BIN view
;
; Topic 2 - Calculator (Display)
;   Basic 1: string of symbols, 1 line ..... STRING_DEMO, C then 9 (LMODE_1)
;   Basic 2: string of symbols, 2 lines .... STRING_DEMO, C then 0 (LMODE_2)
;            the same choice also lays out every answer - one line "1 + 1 = 2",
;            or two lines "1 + 1 =" over "2". Default is one line.
;   Basic 3: display data from an input .... SHOW_EQUATION (live key echo)
;   Extra 1: 2-line strings everywhere ..... all menus, splash, lock screen
;   Extra 2: patterns ...................... JOKE_DEMO bar animation + CGRAM
;   Extra 3: auto scrolling ................ AUTO_VIEW
;   Extra 4: manual scrolling .............. MANUAL_VIEW
;   Extra 5: power-save screen that locks like a phone, custom characters,
;            indicator LEDs, the armed prank
;===============================================================================

;===============================================================================
; COURSE CONFORMANCE
;-------------------------------------------------------------------------------
; Everything here is taught in the lecture notes - no instruction outside the
; syllabus is used, and the five pitfalls the notes list are all avoided:
;   ORG 0000H / LJMP MAIN / ORG 0030H ... END .. Ch2a directives
;   A-F hex immediates always written with a leading 0 (#0FFH, not #FFH)
;   every SUBB has CLR C in front of it, because 8051 has no plain SUB
;   PUSH / POP use direct addressing (PUSH ACC, never PUSH A)
;   only @R0 and @R1 are used as pointers, never @R2..@R7
;   only register bank 0 is used, so the stack at 08H cannot collide with it
;
; Deliberate choice worth explaining in the viva: LCALL is used throughout
; rather than the 2-byte ACALL. ACALL can only reach inside one 2K page and this
; program is about 4.2K, so ACALL would break silently as the code grows. ROM is
; only half full, so the extra byte per call costs nothing that matters.
;===============================================================================

LCD_BUS        EQU P1
KEY_BUS        EQU P2

LED_ERROR      BIT P3.0           ; red
LED_RUN        BIT P3.1           ; orange
LED_OK         BIT P3.2           ; green
LED_POWER      BIT P3.3           ; blue
LCD_RS         BIT P3.5
LCD_RW         BIT P3.6
LCD_EN         BIT P3.7

KEY_IDLE       EQU 0F0H

; Scroll modes. There is deliberately no "off": text longer than the screen has
; to be reachable, so the only real choice is who moves the window.
SCR_MANUAL     EQU 1              ; you drive it with * and D
SCR_AUTO       EQU 2              ; it walks along by itself

; Lengths of the three scrolling option lists near the end of this file. The
; MCU 8051 IDE assembler will not evaluate '$-LABEL' in an EQU, so these are
; counted by hand. Edit a list and you must edit its length here too, or the
; menu scrolls into rubbish (too big) or hides its last options (too small).
AMENU_LEN      EQU 67
BMENU_LEN      EQU 61
CMENU_LEN      EQU 154

; How many lines the display uses, chosen with C then 9 / C then 0. It sets both
; the string screen and the layout of every answer (RESULT_EXIT).
LMODE_1        EQU 1              ; one line  - Topic 2 basic 1, and 1 + 1 = 2
LMODE_2        EQU 2              ; two lines - Topic 2 basic 2, "1 + 1 =" over 2

CMD_FUNC       EQU 038H
; The same function set with N cleared: 8-bit bus, 5x8 font, but ONE display
; line instead of two. On a 16x2 module the controller then drives only the
; top row - the bottom row is not blanked, it stops being multiplexed at all.
CMD_FUNC1      EQU 030H
CMD_ON         EQU 00CH
CMD_ENTRY      EQU 006H
CMD_CLEAR      EQU 001H
CMD_CGRAM      EQU 040H
LINE1          EQU 080H
LINE2          EQU 0C0H
LCD_COLS       EQU 16
EQ_WIN         EQU 15             ; 15 characters + the '_' cursor

; Custom characters. Codes 08H..0FH are used instead of 00H..07H so that a
; custom character never looks like the 0 that terminates a string.
CH_SQRT        EQU 008H           ; square-root sign
CH_SQ2         EQU 009H           ; superscript two
CH_BAR1        EQU 00AH           ; wave/bar glyphs, 1 to 7 rows tall
CH_BAR3        EQU 00BH
CH_BAR5        EQU 00CH
CH_BAR7        EQU 00DH
CH_SMILE       EQU 00EH
CH_HEART       EQU 00FH

; Operation codes -------------------------------------------------------------
OP_ADD         EQU 1
OP_SUB         EQU 2
OP_MUL         EQU 3
OP_DIV         EQU 4
OP_POW         EQU 5
OP_MOD         EQU 6
OP_AND         EQU 7
OP_OR          EQU 8
OP_XOR         EQU 9
OP_NAND        EQU 10
OP_NOR         EQU 11
OP_XNOR        EQU 12
OP_LOGIC_CNT   EQU 6             ; how many opcodes OP_AND..OP_XNOR spans
OP_POS         EQU 13            ; prefix positive sign
OP_NEG         EQU 14            ; prefix negative sign
OP_SQUARE      EQU 15            ; prefix square
OP_SQRT        EQU 16            ; prefix square root
OP_TENPOW      EQU 17            ; prefix 10^x
OP_NOT         EQU 18            ; prefix bitwise NOT
OP_PREFIX_END  EQU 19            ; first opcode after the prefix range

; Bit flags (byte 20H is bit addressable) -------------------------------------
F_NEG          BIT 000H           ; current result is negative
F_PRANK        BIT 001H           ; the 1+1 prank is armed (C then 7)
F_SLEEP        BIT 002H           ; power-save screen is showing
F_PEND         BIT 003H           ; refresh the entry screen on the next key
F_ANS          BIT 004H           ; an answer exists
F_TMP          BIT 005H           ; scratch bit (division)
F_SEED         BIT 006H           ; operand 1 was seeded from Ans
F_ANSNEG       BIT 007H           ; stored answer is negative

; Internal RAM ----------------------------------------------------------------
OP1_LO         EQU 021H           ; first operand, 16-bit
OP1_HI         EQU 022H
CURVAL         EQU 023H           ; operand being typed, low byte (0..65535)
DIGCNT         EQU 024H           ; digits typed into CURVAL (0..20)
OPCODE         EQU 025H           ; pending binary or prefix operation
OPSYMLEN       EQU 026H           ; characters the operator printed (for CLR)
SAVE_CUR       EQU 027H           ; operand 1 low byte, kept for CLR undo
SAVE_DIG       EQU 028H
NUM_LO         EQU 029H           ; 16-bit working accumulator
NUM_HI         EQU 02AH
LINE_MODE      EQU 02BH           ; LMODE_1 or LMODE_2, chosen from the C menu
DIVISOR        EQU 02CH           ; divisor low byte for DIV16
REMAIN         EQU 02DH           ; remainder low byte from DIV16
TMPL           EQU 02EH
TMPH           EQU 02FH
ANS_LO         EQU 030H           ; last answer
ANS_HI         EQU 031H
EQ_LEN         EQU 032H           ; characters in the equation buffer
OUT_LEN        EQU 033H           ; characters in the output buffer
VIEW_POS       EQU 034H           ; scroll window offset
SCR_MAX        EQU 035H           ; largest useful VIEW_POS
SCR_MODE       EQU 036H           ; SCR_MANUAL or SCR_AUTO
FMT_MODE       EQU 037H           ; bit 0 = hex, bit 1 = binary, bit 2 = decimal
                                  ; exactly ONE of the three is ever set
IDLE_LO        EQU 038H           ; power-save idle counter
IDLE_HI        EQU 039H
PEND_KEY       EQU 03AH           ; key already read but not yet used
KEYTMP         EQU 03BH
CNT1           EQU 03CH
CNT2           EQU 03DH
TMPA           EQU 03EH
TMPB           EQU 03FH
TMPC           EQU 040H           ; scratch; also DIVISOR_HI during division
DIVISOR_HI     EQU TMPC
CURVAL_HI      EQU 041H           ; operand being typed, high byte
SAVE_CUR_HI    EQU 042H           ; operand 1 high byte, kept for CLR undo
REMAIN_HI      EQU 043H           ; high byte of the division remainder
; Buffers. Everything stays inside the 128 bytes of internal RAM (00..7FH) that
; Topic 2 describes, so no upper-RAM (8052-only) addressing is needed.
;   00H..07H  register bank 0 (R0..R7)
;   08H..1FH  stack - SP starts at 07H, which is the power-up default
;   20H       eight bit flags (bit addressable area)
;   21H..43H  variables listed above
;   44H..7CH  the three buffers below
; Only register bank 0 is used, so the stack cannot collide with banks 1..3.
STACK_TOP      EQU 007H           ; stack grows upward from 08H to 1FH
EQ_BUF         EQU 044H           ; 20 bytes: 44H..57H
EQ_MAX         EQU 20
DIG_ANS        EQU 0FFH          ; DIGCNT value meaning "operand recalled from Ans"
OUT_BUF        EQU 058H           ; 32 bytes: 58H..77H
OUT_MAX        EQU 32
DIGBUF         EQU 078H           ; 5 bytes: 78H..7CH, decimal conversion scratch
; The same five bytes, under a second name. Only OUT_DEC16 uses DIGBUF, and
; decimal conversion cannot possibly run while the lock screen is up, so the
; wake-up lock borrows them to park the equation that PW_LOCK is about to
; overwrite. The two uses can never overlap.
EQ_PARK_LEN    EQU 078H           ; saved EQ_LEN
EQ_PARK_BUF    EQU 079H           ; saved EQ_BUF[0..3] - all the lock can touch
PW_TRIES       EQU 07DH           ; wrong password attempts so far (0..3)

; Password state that has to survive the RESET button ---------------------------
; Internal RAM keeps its contents through a reset for as long as VCC stays up -
; only a real power cut scrambles it. So the state is stored twice: PW_STATE and
; PW_MIRROR, which is its ones complement. If the two still agree at start-up
; this was a warm reset and the state is genuine; if they do not, the board was
; just powered on and the bytes are random rubbish.
PW_STATE       EQU 07EH           ; bit 7   = password enabled
                                  ; bits 0-3 = lockout seconds still to serve
PW_MIRROR      EQU 07FH           ; NOT PW_STATE
PW_BIT_ON      EQU 080H           ; the "password enabled" bit inside PW_STATE

; Cold power-up default: 080H = password ON, 000H = password OFF.
PW_DEFAULT     EQU 080H
PW_LOCK_SECS   EQU 5              ; cooling-off seconds after three wrong tries

; Timing ----------------------------------------------------------------------
; MS_LOOPS 1 for a fast simulation; 20 for the real 11.0592 MHz board.
MS_LOOPS       EQU 20
US50_LOOPS     EQU 23
MS2_LOOPS      EQU 40

; Idle scan passes (about 1 ms each on hardware) before the power-save screen.
IDLE_LIMIT_H   EQU 027H           ; 2710H = 10000 passes (~10 s on hardware)
IDLE_LIMIT_L   EQU 010H

; The same 10 seconds counted in 50 ms ticks, for the menu loop.
MENU_IDLE      EQU 200

; How long the start-up screen is held, counted in half-seconds.
; 8 = 4 seconds. Raise it if you want longer on camera during the demo.
SPLASH_TIME    EQU 8

; Interrupt vectors -----------------------------------------------------------
                ORG 0000H
                LJMP MAIN
                ORG 0003H
                RETI
                ORG 000BH
                RETI
                ORG 0013H
                RETI
                ORG 001BH
                RETI
                ORG 0023H
                RETI

;===============================================================================
; MAIN
;===============================================================================
                ORG 0030H
MAIN:           MOV SP,#STACK_TOP
                LCALL PORT_INIT
                SETB LED_POWER             ; blue LED: calculator is on
                MOV PEND_KEY,#0
                MOV SCR_MODE,#SCR_MANUAL   ; you drive the scrolling by default
                MOV FMT_MODE,#004H         ; decimal is the power-up base
                MOV LINE_MODE,#LMODE_1     ; answers start on ONE line: 1 + 1 = 2
                MOV ANS_LO,#0
                MOV ANS_HI,#0
                CLR F_SLEEP
                CLR F_ANS
                CLR F_ANSNEG
                LCALL LCD_INIT
                LCALL LCD_CGRAM            ; load the eight custom characters

; Warm reset or cold power-up? On a cold start the password state is rubbish and
; has to be replaced by the built-in default.
                LCALL PW_TEST
                JC MAIN_WARM
                MOV A,#PW_DEFAULT
                LCALL PW_SAVE
MAIN_WARM:      LCALL SPLASH

; A lockout that was still running when RESET was pressed is finished first, so
; the reset button cannot be used to skip the cooling-off period.
                MOV A,PW_STATE
                ANL A,#00FH
                JZ MAIN_ASK
                LCALL PW_SERVE

MAIN_ASK:       MOV A,PW_STATE
                JNB ACC.7,MAIN_OPEN        ; password switched off: go straight in
                LCALL PW_LOCK              ; must unlock before the calculator runs
MAIN_OPEN:      LCALL RESET_STATE
                LCALL FRESH_SCREEN

; A new entry line. Variables are cleared now, but the screen is only redrawn
; when the next key arrives so the previous result stays readable.
NEW_LINE:       LCALL RESET_STATE
                SETB F_PEND

MAIN_LOOP:      LCALL GET_KEY
                MOV KEYTMP,A
                JNB F_PEND,ML_GO
                CLR F_PEND
                LCALL FRESH_SCREEN
ML_GO:          MOV A,KEYTMP
                CJNE A,#'A',ML_B
                LCALL MENU_ARITH
                LJMP MAIN_LOOP
ML_B:           CJNE A,#'B',ML_C
                LCALL MENU_LOGIC
                LJMP MAIN_LOOP
ML_C:           CJNE A,#'C',ML_STAR
                LCALL MENU_DISPLAY
                LJMP MAIN_LOOP
ML_STAR:        CJNE A,#'*',ML_HASH
                LCALL DO_CLEAR
                LJMP MAIN_LOOP
ML_HASH:        CJNE A,#'#',ML_D
                LJMP DO_EQUALS
ML_D:           CJNE A,#'D',ML_DIGIT
                LJMP DO_ANS

; Only 0..9 may reach this point; anything else is an input error.
ML_DIGIT:       CLR C
                SUBB A,#'0'
                JC ML_BADKEY
                MOV TMPA,A
                CLR C
                SUBB A,#10
                JNC ML_BADKEY
                MOV A,OPCODE               ; "Ans" cannot be typed over
                JNZ ML_ONSECOND
                JB F_SEED,ML_ONANS
                SJMP ML_DOK
ML_ONSECOND:    MOV A,DIGCNT
                CJNE A,#DIG_ANS,ML_DOK
ML_ONANS:       MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
ML_DOK:         MOV A,EQ_LEN
                CJNE A,#EQ_MAX,ML_ROOM
                MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT
ML_ROOM:        MOV A,TMPA
                LCALL APPEND_DIGIT
                JC ML_OVER                 ; past 65535: too big for anything
                MOV A,OPCODE               ; second operand of a logic operation?
                LCALL IS_LOGIC_OP
                JNC ML_ECHO                ; no: the full 16-bit range is allowed
                MOV A,CURVAL_HI
                JNZ ML_WIDE                ; yes, and this digit pushed it past 255
ML_ECHO:        MOV A,KEYTMP               ; echo the key that was pressed
                LCALL EQ_APPEND
                LCALL SHOW_EQUATION
                LJMP MAIN_LOOP
ML_OVER:        MOV DPTR,#ERR_RANGE
                LJMP ERR_EXIT
ML_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT
ML_BADKEY:      MOV DPTR,#ERR_KEY
                LJMP ERR_EXIT

; Common exits. Both reset the stack, because they are reached from inside
; nested calls (menu handlers, EVALUATE, ...) that never return.
; The answer is stored FIRST, because line 1 now ends with it: EQ_APPEND_ANS
; reads ANS to build the "=2" it appends. That is why the equation is drawn
; here rather than on the way in.
RESULT_EXIT:    MOV SP,#STACK_TOP
                MOV ANS_LO,NUM_LO
                MOV ANS_HI,NUM_HI
                SETB F_ANS
                CLR F_ANSNEG
                JNB F_NEG,RX_TEXT
                SETB F_ANSNEG
; How a finished calculation is laid out is exactly what C9 and C0 choose, by
; way of LINE_MODE:
;
;   LMODE_1  one line   line 1 reads "1 + 1 = 2" and line 2 stays blank
;   LMODE_2  two lines   line 1 reads "1 + 1 =" and the answer sits on line 2
;
; One-line mode still drops back to line 2 when that line has something to add:
; the answer would not fit above, or hex/binary is switched on and carries forms
; line 1 has not got - which is also the long text the scrolling demo needs.
; The carry from EQ_APPEND_ANS answers the first question, and is tested at once
; because BUILD_ANS_TEXT divides further down and would disturb the flags.
RX_TEXT:        MOV A,LINE_MODE
                CJNE A,#LMODE_2,RX_ONE
                SJMP RX_TWO                ; two lines: leave the equation alone
RX_ONE:         MOV A,FMT_MODE
                JNB ACC.2,RX_TWO           ; hex or binary: the answer goes below,
                                           ; so line 1 stops at the '='
                LCALL EQ_APPEND_ANS        ; line 1 becomes the whole sum: 1 + 1 = 2
                JC RX_TWO                  ; it did not fit - line 2 must show it
                LCALL SHOW_EQ_FINAL        ; ... with no cursor after it
                MOV DPTR,#MSG_BLANK        ; decimal only: line 1 already said it
                LCALL SHOW_LINE2
                CLR  LED_RUN                ; computing finished
                LCALL SUCCESS_SIGNAL
                LJMP NEW_LINE
RX_TWO:         LCALL SHOW_EQ_FINAL
                LCALL BUILD_ANS_TEXT
                MOV VIEW_POS,#0
                LCALL CALC_SCRMAX
                LCALL RENDER_OUT
                CLR  LED_RUN                ; computing finished
                LCALL SUCCESS_SIGNAL
                LCALL SCROLL_VIEW
                LJMP NEW_LINE

ERR_EXIT:       MOV SP,#STACK_TOP          ; DPTR = error message
                LCALL SHOW_ERROR
                LJMP NEW_LINE

; '#' - evaluate the pending binary or prefix operation.
; '=' on a COMPLETELY empty line does nothing - no answer, no error, no change
; on screen. A real calculator behaves the same way: there is nothing to work
; out, so it just sits there. The check has to happen before the '=' is added to
; the equation, otherwise a stray '=' would be left on line 1.
DO_EQUALS:      MOV A,OPCODE               ; an operator waiting?
                JNZ DEQ_GO
                JB F_SEED,DEQ_GO           ; or "Ans" on the line?
                MOV A,DIGCNT               ; or some digits typed?
                JNZ DEQ_GO
                LJMP MAIN_LOOP             ; nothing at all: ignore the key
; The '=' gets a space on each side, so the line reads "1 + 1 = 2" and not
; "1+1=2". Only the left-hand space belongs here; the right-hand one cannot be
; written yet, because the answer does not exist until EVALUATE has run, so
; EQ_APPEND_ANS adds it when it copies the digits on. That leaves '=' as the last
; character on the line, which is exactly what EQ_APPEND_ANS tests for.
DEQ_GO:         MOV A,#' '
                LCALL EQ_APPEND
                JC DEQ_FULL
                MOV A,#'='
                LCALL EQ_APPEND
                JC DEQ_FULL
                LCALL SHOW_EQUATION
                SETB LED_RUN               ; computing in progress
                MOV DPTR,#MSG_WAIT
                LCALL SHOW_LINE2
                LCALL CHECK_PRANK          ; armed 1+1 never reaches EVALUATE
                LCALL EVALUATE
                LJMP RESULT_EXIT
DEQ_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

; The prank. C then 7 toggles F_PRANK on and off, and while it is ON every
; completed sum shows the joke screen instead of the answer. It does not matter
; which sum - 12+34, 204 AND 170, 2^10, or a recalled Ans - only that there was
; something to work out. It STAYS on until you press C then 7 again, so you can
; set it and walk away.
;
; "Ans =" springs it too. A recalled answer is a real operand, but it carries no
; OPCODE: the line records it in F_SEED instead. Testing OPCODE on its own missed
; that, which made press-D-then-= the one route that got a straight answer out of
; an armed calculator - exactly the case someone tries first.
;
; A bare "1 =" still carries neither an opcode nor a seed, so typing a number and
; pressing = is deliberately left alone.
;
; It sits in DO_EQUALS ahead of EVALUATE, so the sum never even runs. Like
; RESULT_EXIT and ERR_EXIT this never returns to its caller, so it resets the
; stack first; the return address pushed by the LCALL is simply discarded.
CHECK_PRANK:    JNB F_PRANK,CP_NO
                MOV A,OPCODE               ; an A- or B-menu operation, or
                JNZ CP_GO
                JNB F_SEED,CP_NO           ; a recalled Ans standing on its own
CP_GO:          CLR LED_RUN                ; drop the "computing" light
                MOV SP,#STACK_TOP
                LCALL JOKE_DEMO
                LJMP NEW_LINE
CP_NO:          RET

; 'D' - Ans. What it does depends on where you are in the expression:
;   an operator is pending  -> insert the answer as the SECOND operand (4+Ans)
;   otherwise               -> start a fresh line seeded with it   (Ans+4)
DO_ANS:         JNB F_ANS,DA_FRESH         ; no answer stored yet
                MOV A,OPCODE
                JZ DA_FIRST
                MOV A,DIGCNT
                JNZ DA_BAD                 ; a second operand is already there
                MOV A,OPCODE               ; recalling Ans into a logic operation?
                LCALL IS_LOGIC_OP
                JNC DA_TAKE
                MOV A,ANS_HI
                JNZ DA_WIDE                ; the stored answer will not fit in 8 bits
DA_TAKE:        MOV CURVAL,ANS_LO
                MOV CURVAL_HI,ANS_HI
                MOV DIGCNT,#DIG_ANS        ; marks "this operand is Ans"
                LCALL EQ_PUT_ANS
                JC DA_FULL
                LCALL SHOW_EQUATION
                LJMP MAIN_LOOP

DA_FIRST:       LCALL RESET_STATE          ; new line, Ans as the first operand
                MOV OP1_LO,ANS_LO
                MOV OP1_HI,ANS_HI
                SETB F_SEED
                LCALL EQ_PUT_ANS
                JC DA_FULL
                LCALL FRESH_SCREEN
                CLR F_PEND
                LJMP MAIN_LOOP

DA_FRESH:       LCALL RESET_STATE          ; nothing stored: just a blank line
                LCALL FRESH_SCREEN
                CLR F_PEND
                LJMP MAIN_LOOP

DA_BAD:         MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DA_FULL:        MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT
DA_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT

; Write the three characters "Ans" into the equation.
EQ_PUT_ANS:     MOV A,#'A'
                LCALL EQ_APPEND
                MOV A,#'n'
                LCALL EQ_APPEND
                MOV A,#'s'
                LCALL EQ_APPEND
                JC EPA_FULL
                RET
EPA_FULL:       SETB C
                RET

; '*' - clear one character, or clear everything on an empty line.
DO_CLEAR:       MOV A,EQ_LEN
                JZ DC_ALL
                MOV A,DIGCNT
                JZ DC_OPER
                CJNE A,#DIG_ANS,DC_DIGIT
                MOV A,EQ_LEN               ; remove a recalled "Ans" in one press
                CLR C
                SUBB A,#3
                MOV EQ_LEN,A
                MOV DIGCNT,#0
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                LCALL SHOW_EQUATION
                RET
DC_DIGIT:       DEC EQ_LEN                 ; remove one typed digit
                DEC DIGCNT
                MOV NUM_LO,CURVAL
                MOV NUM_HI,CURVAL_HI
                MOV DIVISOR,#10
                MOV DIVISOR_HI,#0
                LCALL DIV16
                MOV CURVAL,NUM_LO
                MOV CURVAL_HI,NUM_HI
                LCALL SHOW_EQUATION
                RET
DC_OPER:        MOV A,OPCODE
                JZ DC_SEED
                MOV A,EQ_LEN               ; remove the whole operator symbol
                CLR C
                SUBB A,OPSYMLEN
                MOV EQ_LEN,A
                MOV OPCODE,#0
                MOV OPSYMLEN,#0
                MOV CURVAL,SAVE_CUR        ; give operand 1 back to the user
                MOV CURVAL_HI,SAVE_CUR_HI
                MOV DIGCNT,SAVE_DIG
                LCALL SHOW_EQUATION
                MOV DPTR,#MSG_BLANK
                LCALL SHOW_LINE2
                RET
DC_SEED:        LCALL RESET_STATE          ; only "Ans" was on the line
                LCALL SHOW_EQUATION
                RET
DC_ALL:         LCALL RESET_STATE
                LCALL FRESH_SCREEN
                MOV DPTR,#MSG_CLEARED
                LCALL SHOW_LINE2
                SETB F_PEND
                RET

;===============================================================================
; PASSWORD LOCK
;-------------------------------------------------------------------------------
; The calculator will not run until the four-digit password (1234) is typed,
; unless the password has been switched off with C then D. Three wrong tries
; lock the keypad for PW_LOCK_SECS seconds, counting down on screen; that
; countdown is stored in PW_STATE so the RESET button cannot skip it.
; The digits are collected in EQ_BUF, which is free at this point.
;===============================================================================
; Store a new password state in A, together with its mirror. A is preserved.
PW_SAVE:        MOV PW_STATE,A
                CPL A
                MOV PW_MIRROR,A
                CPL A
                RET

; Carry = 1 if PW_STATE and PW_MIRROR still agree, i.e. the state survived a
; reset. Carry = 0 means this is a cold power-up and the bytes mean nothing.
PW_TEST:        MOV A,PW_STATE
                CPL A
                CJNE A,PW_MIRROR,PW_TEST_NO
                SETB C
                RET
PW_TEST_NO:     CLR C
                RET

; C-menu D: switch the start-up password on or off. Returns DPTR pointing at the
; message to show. Like every other setting here it survives the reset button but
; not a power cut, because it lives in RAM; change PW_DEFAULT to move the
; power-up default itself.
PW_TOGGLE:      MOV A,PW_STATE
                XRL A,#PW_BIT_ON
                LCALL PW_SAVE
                MOV DPTR,#MSG_PWOFF
                JNB ACC.7,PW_TOG_END
                MOV DPTR,#MSG_PWON
PW_TOG_END:     RET

PW_LOCK:        MOV PW_TRIES,#0
PW_ASK:         MOV EQ_LEN,#0              ; no digits typed yet
                MOV DPTR,#MSG_PW1
                LCALL SHOW_LINE1
                LCALL PW_SHOW
PW_KEY:         LCALL PW_GETKEY
                CJNE A,#'*',PW_DIGIT
                MOV A,EQ_LEN               ; '*' rubs out one digit
                JZ PW_KEY
                DEC EQ_LEN
                LCALL PW_SHOW
                SJMP PW_KEY
PW_DIGIT:       CLR C                      ; ignore anything that is not 0..9
                SUBB A,#'0'
                JC PW_KEY
                MOV TMPA,A
                CLR C
                SUBB A,#10
                JNC PW_KEY
                MOV A,EQ_LEN
                CJNE A,#4,PW_STORE         ; already four digits: ignore
                SJMP PW_KEY
PW_STORE:       ADD A,#EQ_BUF
                MOV R0,A
                MOV A,TMPA
                MOV @R0,A
                INC EQ_LEN
                LCALL PW_SHOW
                MOV A,EQ_LEN
                CJNE A,#4,PW_KEY           ; wait until all four are in
                LCALL PW_CHECK
                JC PW_OK
                MOV DPTR,#MSG_PWBAD        ; wrong password
                LCALL SHOW_LINE2
                LCALL ERROR_SIGNAL
                INC PW_TRIES
                MOV A,PW_TRIES
                CJNE A,#3,PW_ASK           ; fewer than three tries: ask again
                LCALL PW_LOCKOUT
                MOV PW_TRIES,#0
                SJMP PW_ASK
PW_OK:          MOV DPTR,#MSG_PWOK
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_WELCOME
                LCALL SHOW_LINE2
                MOV R3,#2                  ; green blinks twice to confirm
PW_CHEER:       SETB LED_OK
                MOV R5,#150
                LCALL DELAY_MS
                CLR  LED_OK
                MOV R5,#150
                LCALL DELAY_MS
                DJNZ R3,PW_CHEER
                SETB LED_OK                ; then hold it for the welcome
                LCALL DELAY_500MS
                CLR  LED_OK
                MOV EQ_LEN,#0              ; do not leave the digits on screen
                RET

; Wait for one key without the power-save timer, which must not run here.
; Wait for one key on the lock screen. This cannot use GET_KEY, because GET_KEY
; may call PW_LOCK itself when it wakes - that would recurse. So the power-save
; timer is reimplemented here, and it behaves the way a phone does: leave the
; lock screen alone long enough and it drops back to the home screen, then the
; next key brings the lock screen back rather than counting as a digit.
PW_GETKEY:      MOV IDLE_LO,#0
                MOV IDLE_HI,#0
PWG_LOOP:       LCALL SCAN_ONCE
                JC PWG_HIT
                MOV R5,#1
                LCALL DELAY_MS             ; about 1 ms per pass
                JB F_SLEEP,PWG_LOOP        ; home screen already up: just wait
                MOV A,IDLE_LO
                ADD A,#1
                MOV IDLE_LO,A
                MOV A,IDLE_HI
                ADDC A,#0
                MOV IDLE_HI,A
                CJNE A,#IDLE_LIMIT_H,PWG_LOOP
                MOV A,IDLE_LO
                CJNE A,#IDLE_LIMIT_L,PWG_LOOP
                SETB F_SLEEP               ; idle too long: show the home screen
                LCALL SHOW_SLEEP
                SJMP PWG_LOOP
PWG_HIT:        LCALL FINISH_KEY
                JNB F_SLEEP,PWG_DONE       ; normal key: hand it back
                CLR F_SLEEP                ; the waking key is discarded
                MOV EQ_LEN,#0              ; waking clears any half-typed code
                MOV DPTR,#MSG_PW1
                LCALL SHOW_LINE1
                LCALL PW_SHOW
                SJMP PW_GETKEY             ; and wait again from the top
PWG_DONE:       RET

; Show the four-character password field: '*' for each digit typed, '_' for
; the rest, so you can see how many digits have gone in without showing them.
PW_SHOW:        MOV A,#LINE2
                LCALL LCD_WCMD
                MOV R2,#4
                MOV R3,#0
PWS_LOOP:       MOV A,R3
                CLR C
                SUBB A,EQ_LEN
                JC PWS_STAR
                MOV A,#'_'
                SJMP PWS_PUT
PWS_STAR:       MOV A,#'*'
PWS_PUT:        LCALL LCD_WDATA
                INC R3
                DJNZ R2,PWS_LOOP
                MOV R4,#12                 ; blank the rest of the line
                LCALL LCD_SPACES
                RET

; Compare the four typed digits with PW_CODE. Carry = 1 means they match.
PW_CHECK:       MOV R2,#0
PW_CMP:         MOV DPTR,#PW_CODE
                MOV A,R2
                MOVC A,@A+DPTR             ; the expected character, e.g. '1'
                CLR C
                SUBB A,#'0'                ; turn it into the value 1
                MOV TMPB,A
                MOV A,R2
                ADD A,#EQ_BUF
                MOV R0,A
                MOV A,@R0                  ; the digit that was typed
                CJNE A,TMPB,PW_FAIL
                INC R2
                MOV A,R2
                CJNE A,#4,PW_CMP
                SETB C                     ; all four matched
                RET
PW_FAIL:        CLR C
                RET

; Cooling-off period after three wrong tries: a countdown on line 2 with the red
; LED held on. The seconds still to serve live in the low nibble of PW_STATE,
; which survives a reset, so pressing RESET during the countdown does not skip
; it - MAIN sees the part-served lockout and calls PW_SERVE to finish it.
PW_LOCKOUT:     MOV A,PW_STATE             ; load the counter with the full time
                ANL A,#0F0H
                ORL A,#PW_LOCK_SECS
                LCALL PW_SAVE

; The ORANGE LED marks the cooling-off period. Red is left alone so it keeps
; meaning "an error just happened" - during the lockout nothing is going wrong,
; you are simply being made to wait. Orange is also the LED you would otherwise
; never see, because a calculation finishes far too fast to notice.
;
; It BLINKS rather than sitting on, and the blink is not decorative: the loop
; already spends one second per count as two DELAY_500MS calls, so lighting the
; LED across the first and clearing it across the second gives exactly one flash
; per second remaining. Count the flashes and you know the wait without reading
; the screen. No timer and no extra delay - just moving two existing lines.
PW_SERVE:       MOV DPTR,#MSG_PWLOCK
                LCALL SHOW_LINE1
PWL_SEC:        MOV A,#LINE2
                LCALL LCD_WCMD
                MOV DPTR,#MSG_PWWAIT
PWL_TXT:        CLR A
                MOVC A,@A+DPTR
                JZ PWL_NUM
                LCALL LCD_WDATA
                INC DPTR
                SJMP PWL_TXT
PWL_NUM:        MOV A,PW_STATE             ; print the seconds still to go
                ANL A,#00FH
                MOV B,#10
                DIV AB
                JZ PWL_ONES                ; under ten: no tens digit
                ADD A,#'0'
                LCALL LCD_WDATA
PWL_ONES:       MOV A,B
                ADD A,#'0'
                LCALL LCD_WDATA
                MOV A,#'s'
                LCALL LCD_WDATA
                MOV R4,#8
                LCALL LCD_SPACES
                SETB LED_RUN               ; one flash per second still to serve
                LCALL DELAY_500MS
                CLR  LED_RUN
                LCALL DELAY_500MS
                MOV A,PW_STATE             ; one more second served
                DEC A                      ; the counter is never 0 here, so this
                LCALL PW_SAVE              ; cannot borrow into the enable bit
                ANL A,#00FH
                JNZ PWL_SEC
                CLR  LED_RUN               ; already off, but do not rely on it
                RET

; Clear the working state. ANS, SCR_MODE, FMT_MODE and F_PRANK are kept.
RESET_STATE:    MOV OP1_LO,#0
                MOV OP1_HI,#0
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                MOV DIGCNT,#0
                MOV OPCODE,#0
                MOV OPSYMLEN,#0
                MOV SAVE_CUR,#0
                MOV SAVE_CUR_HI,#0
                MOV SAVE_DIG,#0
                MOV EQ_LEN,#0
                MOV NUM_LO,#0
                MOV NUM_HI,#0
                CLR F_SEED
                CLR F_NEG
                RET

;===============================================================================
; MENUS
;===============================================================================
; 'A' - arithmetic menu. Binary choices fall through to SET_BINARY, unary
; choices compute straight away.
MENU_ARITH:     MOV DPTR,#MSG_A1
                LCALL SHOW_LINE1
                MOV CNT2,#AMENU_LEN
                MOV DPTR,#AMENU_TEXT
                LCALL MENU_SCROLL
                CJNE A,#'1',MA_2
                MOV R7,#OP_ADD
                MOV DPTR,#SYM_ADD
                LJMP SET_BINARY
MA_2:           CJNE A,#'2',MA_3
                MOV R7,#OP_SUB
                MOV DPTR,#SYM_SUB
                LJMP SET_BINARY
MA_3:           CJNE A,#'3',MA_4
                MOV R7,#OP_MUL
                MOV DPTR,#SYM_MUL
                LJMP SET_BINARY
MA_4:           CJNE A,#'4',MA_5
                MOV R7,#OP_DIV
                MOV DPTR,#SYM_DIV
                LJMP SET_BINARY
MA_5:           CJNE A,#'5',MA_6
                MOV R7,#OP_POW
                MOV DPTR,#SYM_POW
                LJMP SET_BINARY
MA_6:           CJNE A,#'6',MA_7
                MOV R7,#OP_MOD
                MOV DPTR,#SYM_MOD
                LJMP SET_BINARY
MA_7:           CJNE A,#'7',MA_8
                LJMP DO_SQUARE
MA_8:           CJNE A,#'8',MA_9
                LJMP DO_SQRT
MA_9:           CJNE A,#'9',MA_CANCEL
                LJMP DO_TENPOW
MA_CANCEL:      LCALL FRESH_SCREEN
                RET

; 'B' - logic menu. Every operation here is 8-bit.
MENU_LOGIC:     MOV DPTR,#MSG_B1
                LCALL SHOW_LINE1
                MOV CNT2,#BMENU_LEN
                MOV DPTR,#BMENU_TEXT
                LCALL MENU_SCROLL
                CJNE A,#'1',MB_2
                MOV R7,#OP_AND
                MOV DPTR,#SYM_AND
                LJMP SET_BINARY
MB_2:           CJNE A,#'2',MB_3
                MOV R7,#OP_OR
                MOV DPTR,#SYM_OR
                LJMP SET_BINARY
MB_3:           CJNE A,#'3',MB_4
                MOV R7,#OP_XOR
                MOV DPTR,#SYM_XOR
                LJMP SET_BINARY
MB_4:           CJNE A,#'4',MB_5
                MOV R7,#OP_NAND
                MOV DPTR,#SYM_NAND
                LJMP SET_BINARY
MB_5:           CJNE A,#'5',MB_6
                MOV R7,#OP_NOR
                MOV DPTR,#SYM_NOR
                LJMP SET_BINARY
MB_6:           CJNE A,#'6',MB_7
                MOV R7,#OP_XNOR
                MOV DPTR,#SYM_XNOR
                LJMP SET_BINARY
MB_7:           CJNE A,#'7',MB_CANCEL
                LJMP DO_NOT
MB_CANCEL:      LCALL FRESH_SCREEN
                RET

; Carry = 1 when the opcode in A is one of the six logic operations,
; OP_AND..OP_XNOR. Destroys A; leaves R7, DPTR and every other register alone.
;
; Arithmetic works on the full 16-bit range, logic does not, so the two groups
; have to be told apart at each point where an operand becomes final. That is
; what this test is for.
IS_LOGIC_OP:    CLR C
                SUBB A,#OP_AND
                JC ILO_NO                  ; below AND: an arithmetic operation
                CLR C
                SUBB A,#OP_LOGIC_CNT
                JNC ILO_NO                 ; above XNOR: a prefix operation
                SETB C
                RET
ILO_NO:         CLR C
                RET

; Store the first operand and the pending operation.
; Entry: R7 = operation code, DPTR = zero-terminated symbol to print.
SET_BINARY:     MOV A,OPCODE
                JNZ SB_BAD                 ; one operator at a time
                JB F_SEED,SB_OK            ; operand 1 already holds Ans
                MOV A,DIGCNT
                JZ SB_PREFIX               ; leading + or - is a sign
                MOV OP1_LO,CURVAL
                MOV OP1_HI,CURVAL_HI
; Operand 1 is finished the moment an operator is chosen, so this is the first
; point at which a logic operation can be told it will never fit. Typing is
; never capped at 8 bits - the number was allowed all the way to 65535 - it is
; the B menu that refuses it, which is why "300 x 2" works and "300 AND 2" is
; rejected here rather than four keypresses later at '='.
SB_OK:          MOV A,R7
                LCALL IS_LOGIC_OP
                JNC SB_STORE               ; arithmetic: any 16-bit value is fine
                MOV A,OP1_HI
                JNZ SB_WIDE                ; logic: operand 1 is above 255
SB_STORE:       MOV OPCODE,R7
                MOV SAVE_CUR,CURVAL
                MOV SAVE_CUR_HI,CURVAL_HI
                MOV SAVE_DIG,DIGCNT
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                MOV DIGCNT,#0
                LCALL EQ_APPEND_STR        ; prints the symbol, sets OPSYMLEN
                JC SB_FULL
                LCALL SHOW_EQUATION
                MOV DPTR,#MSG_BLANK
                LCALL SHOW_LINE2
                RET
; An operator pressed on an empty line. + and - are read as a sign, so you can
; still type -12 the way you always could. Everything else chains from the last
; answer, which is what a scientific calculator does when it turns a leading "x"
; into "Ans x". Ans is 0 until the first result, so "x 9 =" gives 0 on a fresh
; calculator - again the same as the real thing.
;
; The symbol is swapped as well as the opcode. SYM_ADD and SYM_SUB are spaced
; for use between two operands (" + "), which is wrong for a sign - it would put
; "- 12" on the line - so a sign prints the bare character instead.
SB_PREFIX:      MOV A,R7
                CJNE A,#OP_ADD,SB_PREFIX_SUB
                MOV R7,#OP_POS
                MOV DPTR,#SYM_POS
                LJMP SET_PREFIX
SB_PREFIX_SUB:  CJNE A,#OP_SUB,SB_ANS
                MOV R7,#OP_NEG
                MOV DPTR,#SYM_NEG
                LJMP SET_PREFIX

SB_ANS:         PUSH DPH                   ; hold on to the operator symbol
                PUSH DPL
                MOV OP1_LO,ANS_LO
                MOV OP1_HI,ANS_HI
                SETB F_SEED
                LCALL EQ_PUT_ANS           ; write "Ans" in front of the operator
                POP DPL
                POP DPH
                JC SB_FULL
                LJMP SB_OK

SB_BAD:         MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
SB_FULL:        MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT
SB_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT

; Start a prefix operation with no operand yet. Entry: R7 = prefix opcode,
; DPTR = symbol to print. The next digits become the unary operand.
SET_PREFIX:     MOV OPCODE,R7
                MOV SAVE_CUR,#0
                MOV SAVE_CUR_HI,#0
                MOV SAVE_DIG,#0
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                MOV DIGCNT,#0
                LCALL EQ_APPEND_STR
                JC SPF_FULL
                LCALL SHOW_EQUATION
                MOV DPTR,#MSG_BLANK
                LCALL SHOW_LINE2
                RET
SPF_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

; 'C' - display menu. The whole option list is ONE long line of text, shown on
; line 2 through the same 16-character window the answer uses. The list is over
; seventy characters, so it ALWAYS scrolls - which makes the scroll modes easy to
; see, unlike the answer, which only outgrows the screen once binary or hex is
; switched on.
;   SCR_MODE = AUTO   the list marches past on its own and wraps round
;   SCR_MODE = MANUAL or OFF   it sits still
;   A and B always step it left and right, so every option stays reachable.
MENU_DISPLAY:   MOV DPTR,#MSG_C1
                LCALL SHOW_LINE1
                MOV CNT2,#CMENU_LEN
                MOV DPTR,#CMENU_TEXT
                LCALL MENU_SCROLL
MD_1:           CJNE A,#'1',MD_2
                MOV SCR_MODE,#SCR_MANUAL
                MOV DPTR,#MSG_SCR1
                LJMP MD_STATUS
MD_2:           CJNE A,#'2',MD_3
                MOV SCR_MODE,#SCR_AUTO
                MOV DPTR,#MSG_SCR2
                LJMP MD_STATUS

; 3, 4 and 5 pick the base the answer is shown in. They are EXCLUSIVE - one
; base at a time - so each key simply replaces FMT_MODE rather than toggling a
; bit, and there is no "keep one base on" case left to guard against.
MD_3:           CJNE A,#'3',MD_4
                MOV FMT_MODE,#002H         ; bit 1 = binary
                MOV DPTR,#MSG_BASEBIN
                LJMP MD_STATUS
MD_4:           CJNE A,#'4',MD_5
                MOV FMT_MODE,#004H         ; bit 2 = decimal
                MOV DPTR,#MSG_BASEDEC
                LJMP MD_STATUS
MD_5:           CJNE A,#'5',MD_6
                MOV FMT_MODE,#001H         ; bit 0 = hexadecimal
                MOV DPTR,#MSG_BASEHEX
                LJMP MD_STATUS

MD_6:           CJNE A,#'6',MD_7
                MOV A,PW_STATE
                JNB ACC.7,MD_6OFF          ; no password set, nothing to lock with
                LCALL PW_LOCK              ; lock the calculator straight away
                LCALL RESET_STATE          ; locking also clears your working
                LJMP MD_BACK
MD_6OFF:        MOV DPTR,#MSG_PWDIS
                LJMP MD_STATUS
MD_7:           CJNE A,#'7',MD_8           ; arm or disarm the prank
                CPL F_PRANK
                JB F_PRANK,MD_7ON
                MOV DPTR,#MSG_PRANKOFF
                LJMP MD_STATUS
MD_7ON:         MOV DPTR,#MSG_PRANKON
                LJMP MD_STATUS
MD_8:           CJNE A,#'8',MD_9
                LCALL PW_TOGGLE            ; returns DPTR = message to show
                LJMP MD_STATUS

; 9 and 0 are the two halves of one choice: how many lines the display uses.
; LINE_MODE carries it, and it governs two things at once - the string screen
; demonstrated right here, which is Topic 2 basics 1 and 2, and the layout of
; every answer from now on (see RESULT_EXIT):
;   9  one line    1 + 1 = 2   all on line 1, line 2 left blank
;   0  two lines   1 + 1 =     on line 1, with the answer on line 2
; Each option records the choice and then shows it, so the option and its
; demonstration are never out of step.
MD_9:           CJNE A,#'9',MD_0
                MOV LINE_MODE,#LMODE_1
                LCALL STRING_DEMO
                SJMP MD_BACK
MD_0:           CJNE A,#'0',MD_BACK        ; anything else, C included, exits
                MOV LINE_MODE,#LMODE_2
                LCALL STRING_DEMO
MD_BACK:        LCALL FRESH_SCREEN
                RET

; Step the menu window one character, wrapping round at both ends.
MD_RIGHT:       MOV A,VIEW_POS
                CJNE A,SCR_MAX,MDR_INC
                MOV VIEW_POS,#0            ; past the end: back to the start
                RET
MDR_INC:        INC VIEW_POS
                RET

MD_LEFT:        MOV A,VIEW_POS
                JZ MDL_WRAP
                DEC VIEW_POS
                RET
MDL_WRAP:       MOV VIEW_POS,SCR_MAX
                RET

; Draw the 16 characters of MENU_TEXT starting at VIEW_POS on line 2. This is
; RENDER_OUT's twin, except the text is read straight out of ROM with MOVC
; instead of from a RAM buffer - the list is far too long to copy into the 32
; bytes of OUT_BUF, and there is only ever one such list, so its address is a
; constant and no pointer variable is needed.
; ---------------------------------------------------------------------------
; SHARED SCROLLING MENU - one implementation for all three menus
; ---------------------------------------------------------------------------
; A, B and C are each one long line of text shown through the 16-character
; window on line 2, driven by the same * and D keys that scroll a long answer.
; Writing them as three static two-line screens did not work: the B menu alone
; needs 47 characters once the options are spaced out, and two lines only hold
; 32. Scrolling removes the limit and there is now one routine instead of three.
;
;   Entry: line 1 already drawn, DPTR = the option list, CNT2 = its length
;   Exit:  A = the key that was pressed (never * or D - those scroll)
;
; DPTR is parked on the stack because FINISH_KEY loads it with KEYMAP.
MENU_SCROLL:    PUSH DPH
                PUSH DPL
                MOV CNT1,#MENU_IDLE        ; 50 ms ticks left before sleeping
                MOV VIEW_POS,#0
                MOV A,CNT2                 ; largest useful window offset
                CLR C
                SUBB A,#LCD_COLS
                JNC MS_MAX
                CLR A
MS_MAX:         MOV SCR_MAX,A
MS_FRAME:       POP DPL                    ; recover the list base
                POP DPH
                PUSH DPH
                PUSH DPL
                LCALL RENDER_SCROLL
MS_TICK:        MOV R4,#4                  ; 4 x 50 ms per automatic step
MS_WAIT:        LCALL SCAN_ONCE
                JC MS_KEY
                MOV R5,#50
                LCALL DELAY_MS
                DJNZ CNT1,MS_ALIVE         ; 10 s with nothing pressed?
                SJMP MS_SLEEP
MS_ALIVE:       DJNZ R4,MS_WAIT
                MOV A,SCR_MODE
                CJNE A,#SCR_AUTO,MS_TICK   ; MANUAL: nothing moves, keep waiting
                LCALL MD_RIGHT             ; AUTO: step the window and redraw
                SJMP MS_FRAME
MS_KEY:         LCALL FINISH_KEY
                MOV CNT1,#MENU_IDLE        ; a real key press: start counting over
                CJNE A,#'*',MS_KEY_D
                LCALL MD_LEFT
                SJMP MS_FRAME
MS_KEY_D:       CJNE A,#'D',MS_DONE
                LCALL MD_RIGHT
                SJMP MS_FRAME
MS_DONE:        POP DPL
                POP DPH
                RET

; Ten seconds untouched inside a menu. Abandon the menu completely and hand the
; sleep to the main loop, the same way RESULT_EXIT and ERR_EXIT abandon whatever
; called them: reset the stack, set F_SLEEP so GET_KEY knows the home screen is
; already up, and jump. The next key wakes it - and asks for the password, if
; one is set. Your half-typed sum is untouched underneath.
MS_SLEEP:       SETB F_SLEEP
                LCALL SHOW_SLEEP
                MOV SP,#STACK_TOP
                LJMP MAIN_LOOP

; Draw 16 characters of the ROM list at DPTR, starting at VIEW_POS, on line 2.
; CNT2 holds the length. LCD_WDATA leaves DPTR alone, so it is set up once by
; the caller rather than reloaded for every character.
RENDER_SCROLL:  MOV A,#LINE2
                LCALL LCD_WCMD
                MOV A,VIEW_POS
                MOV R3,A                   ; index of the character to draw
                MOV R2,#LCD_COLS
RS_LOOP:        MOV A,R3
                CLR C
                SUBB A,CNT2
                JC RS_TEXT                 ; still inside the list
                MOV A,#' '                 ; past the end: pad with a space
                SJMP RS_PUT
RS_TEXT:        MOV A,R3
                MOVC A,@A+DPTR
RS_PUT:         LCALL LCD_WDATA
                INC R3
                DJNZ R2,RS_LOOP
                RET

; Redraw the equation on line 1 and leave a status message on line 2.
MD_STATUS:      LCALL SHOW_EQUATION
                LCALL SHOW_LINE2
                SETB F_PEND
                RET

;===============================================================================
; UNARY FUNCTIONS
;===============================================================================
; Load the operand for a unary function into NUM_HI:NUM_LO. The digits just
; typed are used; if nothing was typed, the previous answer is used instead.
LOAD_UNARY:     MOV A,OPCODE
                JZ LU_FREE
                CLR C
                SUBB A,#OP_POS
                JC LU_NONE                 ; a binary operator is pending
                MOV A,OPCODE
                CLR C
                SUBB A,#OP_PREFIX_END
                JNC LU_NONE                ; not a recognised prefix opcode
                MOV A,DIGCNT
                JZ LU_NONE
                MOV NUM_LO,CURVAL
                MOV NUM_HI,CURVAL_HI
                RET
LU_FREE:        MOV A,DIGCNT
                JZ LU_ANS
                MOV NUM_LO,CURVAL
                MOV NUM_HI,CURVAL_HI
                RET
LU_ANS:         JNB F_SEED,LU_NONE
                JB F_ANSNEG,LU_NEG         ; square root of a negative, etc.
                MOV NUM_LO,OP1_LO
                MOV NUM_HI,OP1_HI
                RET
LU_NEG:         MOV DPTR,#ERR_NEGANS
                LJMP ERR_EXIT
LU_NONE:        MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT

; Leading + or - is a unary sign. The sign is applied when # is pressed.
DO_SIGN:        MOV A,DIGCNT
                JZ DSIGN_BAD
                MOV NUM_LO,CURVAL
                MOV NUM_HI,CURVAL_HI
                CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_NEG,DSIGN_DONE
                MOV A,NUM_LO
                ORL A,NUM_HI
                JZ DSIGN_DONE
                SETB F_NEG
DSIGN_DONE:    LJMP RESULT_EXIT
DSIGN_BAD:     MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT

; x2 - square. Values above 255 overflow the 16-bit result range.
DO_SQUARE:      MOV A,OPCODE
                JZ DSQ_NO_PREFIX
                CJNE A,#OP_SQUARE,DSQ_PENDING
                SJMP DSQ_HAVE
DSQ_NO_PREFIX:  MOV A,DIGCNT
                JNZ DSQ_HAVE
                JB F_SEED,DSQ_HAVE
                MOV R7,#OP_SQUARE
                MOV DPTR,#SYM_SQUARE
                LJMP SET_PREFIX
DSQ_PENDING:    MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DSQ_HAVE:      LCALL LOAD_UNARY
                SETB LED_RUN
                MOV A,NUM_HI
                JNZ DSQ_OVF
                MOV A,NUM_LO
                MOV B,A
                MUL AB
                MOV NUM_LO,A
                MOV NUM_HI,B
                CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_SQUARE,DSQ_SHOW
                LJMP RESULT_EXIT
DSQ_SHOW:       MOV A,#CH_SQ2
                LCALL EQ_APPEND
                JC DSQ_FULL
                LJMP RESULT_EXIT
DSQ_OVF:        MOV DPTR,#ERR_OVF
                LJMP ERR_EXIT
DSQ_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

; sqrt - integer square root of the full 16-bit value.
DO_SQRT:        MOV A,OPCODE
                JZ DSR_NO_PREFIX
                CJNE A,#OP_SQRT,DSR_PENDING
                SJMP DSR_HAVE
DSR_NO_PREFIX:  MOV A,DIGCNT
                JNZ DSR_HAVE
                JB F_SEED,DSR_HAVE
                MOV R7,#OP_SQRT
                MOV DPTR,#SYM_SQRT
                LJMP SET_PREFIX
DSR_PENDING:    MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DSR_HAVE:      LCALL LOAD_UNARY
                SETB LED_RUN
                LCALL SQRT16
                MOV NUM_LO,A
                MOV NUM_HI,#0
                CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_SQRT,DSR_SHOW
                LJMP RESULT_EXIT
DSR_SHOW:       MOV A,#CH_SQRT
                LCALL EQ_PREPEND
                JC DSR_FULL
                LJMP RESULT_EXIT
DSR_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

; 10^x - power of ten. x must be 0..4, because 10^5 needs more than 16 bits.
DO_TENPOW:      MOV A,OPCODE
                JZ DTP_NO_PREFIX
                CJNE A,#OP_TENPOW,DTP_PENDING
                SJMP DTP_HAVE
DTP_NO_PREFIX:  MOV A,DIGCNT
                JNZ DTP_HAVE
                JB F_SEED,DTP_HAVE
                MOV R7,#OP_TENPOW
                MOV DPTR,#SYM_TENPOW
                LJMP SET_PREFIX
DTP_PENDING:    MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DTP_HAVE:      LCALL LOAD_UNARY
                SETB LED_RUN
                MOV A,NUM_HI
                JNZ DTP_OVF
                MOV A,NUM_LO
                CLR C
                SUBB A,#5
                JNC DTP_OVF
                MOV CNT2,NUM_LO            ; CNT2, because MUL16_16 uses CNT1
                MOV NUM_LO,#1
                MOV NUM_HI,#0
                MOV CURVAL,#10             ; MUL16_16 works out NUM = NUM x CURVAL
                MOV CURVAL_HI,#0
                MOV A,CNT2
                JZ DTP_END                 ; 10^0 = 1
DTP_LOOP:       LCALL MUL16_16
                JC DTP_OVF
                DJNZ CNT2,DTP_LOOP
DTP_END:        CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_TENPOW,DTP_SHOW
                LJMP RESULT_EXIT
DTP_SHOW:       MOV A,#'^'                 ; prepended, so it reads "10^x"
                LCALL EQ_PREPEND
                JC DTP_FULL
                MOV A,#'0'
                LCALL EQ_PREPEND
                JC DTP_FULL
                MOV A,#'1'
                LCALL EQ_PREPEND
                JC DTP_FULL
                LJMP RESULT_EXIT
DTP_OVF:        MOV DPTR,#ERR_OVF
                LJMP ERR_EXIT
DTP_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

; NOT - 8-bit ones complement.
DO_NOT:         MOV A,OPCODE
                JZ DN_NO_PREFIX
                CJNE A,#OP_NOT,DN_PENDING
                SJMP DN_HAVE
DN_NO_PREFIX:   MOV A,DIGCNT
                JNZ DN_HAVE
                JB F_SEED,DN_HAVE
                MOV R7,#OP_NOT
                MOV DPTR,#SYM_NOT
                LJMP SET_PREFIX
DN_PENDING:     MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DN_HAVE:        LCALL LOAD_UNARY
                SETB LED_RUN
                MOV A,NUM_HI
                JNZ DN_WIDE
                MOV A,NUM_LO
                CPL A
                MOV NUM_LO,A
                MOV NUM_HI,#0
                CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_NOT,DN_SHOW
                LJMP RESULT_EXIT
DN_SHOW:        MOV A,#' '                 ; prepend "NOT " back to front -
                LCALL EQ_PREPEND           ; EQ_PREPEND only ever inserts ONE
                JC DN_FULL                 ; character at the front
                MOV A,#'T'
                LCALL EQ_PREPEND
                JC DN_FULL
                MOV A,#'O'
                LCALL EQ_PREPEND
                JC DN_FULL
                MOV A,#'N'
                LCALL EQ_PREPEND
                JC DN_FULL
                MOV OPCODE,#OP_NOT         ; NOT typed straight onto a number never
                                           ; set OPCODE, but the answer is still an
                                           ; 8-bit logic result and BUILD_ANS_TEXT
                                           ; reads OPCODE to find that out
                LJMP RESULT_EXIT
DN_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT
DN_FULL:        MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

;===============================================================================
; ARITHMETIC AND LOGIC ENGINE
;===============================================================================
; Evaluate  OP1 <operation> CURVAL  into NUM_HI:NUM_LO, sign in F_NEG.
; Every failure path jumps to ERR_EXIT, so a normal return means success.
EVALUATE:       MOV A,OPCODE
                JZ EV_NO_OPCODE
                CLR C
                SUBB A,#OP_POS
                JC EV_HAVE_OP
                MOV A,OPCODE
                CJNE A,#OP_POS,EV_PREFIX_NEG
                LJMP DO_SIGN
EV_PREFIX_NEG:  CJNE A,#OP_NEG,EV_PREFIX_SQUARE
                LJMP DO_SIGN
EV_PREFIX_SQUARE:
                CJNE A,#OP_SQUARE,EV_PREFIX_SQRT
                LJMP DO_SQUARE
EV_PREFIX_SQRT: CJNE A,#OP_SQRT,EV_PREFIX_TEN
                LJMP DO_SQRT
EV_PREFIX_TEN:  CJNE A,#OP_TENPOW,EV_PREFIX_NOT
                LJMP DO_TENPOW
EV_PREFIX_NOT:  CJNE A,#OP_NOT,EV_BADOP
                LJMP DO_NOT
EV_BADOP:       MOV DPTR,#ERR_SYNTAX       ; an opcode that is not a real prefix
                LJMP ERR_EXIT

; No operator on the line. A real calculator does not call that an error - it
; simply hands back what is on the display. So "1 =" answers 1 and "Ans ="
; answers the stored answer. (A completely empty line never gets here: DO_EQUALS
; ignores the key outright.) Genuinely malformed input still raises ERR SYNTAX
; elsewhere: an operator with no second operand, two operators in a row, or
; digits typed onto Ans.
EV_NO_OPCODE:   CLR F_NEG
                JB F_SEED,EV_BARE_ANS      ; the line holds just "Ans"
                MOV NUM_LO,CURVAL          ; the line holds just a number
                MOV NUM_HI,CURVAL_HI
                RET
EV_BARE_ANS:    MOV NUM_LO,OP1_LO
                MOV NUM_HI,OP1_HI
                MOV C,F_ANSNEG             ; Ans keeps the sign it had
                MOV F_NEG,C
                RET

EV_HAVE_OP:     MOV A,DIGCNT
                JNZ EV_GO
                MOV DPTR,#ERR_SYNTAX       ; second operand missing
                LJMP ERR_EXIT
; A negative Ans cannot be used as an operand. Only the MAGNITUDE is kept in
; ANS_HI:ANS_LO - the sign lives in the F_ANSNEG flag - so carrying on would
; quietly compute with the wrong number: Ans = -3 would behave as +3. Refusing
; is the honest answer, and it is the same principle as ERR 8-BIT ONLY: better
; a clear error than a confident wrong result.
CHECK_ANSNEG:   JNB F_ANSNEG,CAN_OK        ; the stored answer is positive
                JB F_SEED,CAN_BAD          ; operand 1 came from Ans
                MOV A,DIGCNT
                CJNE A,#DIG_ANS,CAN_OK     ; operand 2 came from Ans
CAN_BAD:        MOV DPTR,#ERR_NEGANS
                LJMP ERR_EXIT
CAN_OK:         RET

EV_GO:          LCALL CHECK_ANSNEG
                CLR F_NEG
                MOV NUM_LO,OP1_LO
                MOV NUM_HI,OP1_HI
                MOV A,OPCODE

                CJNE A,#OP_ADD,EV_SUB
                MOV A,NUM_LO
                ADD A,CURVAL
                MOV NUM_LO,A
                MOV A,NUM_HI
                ADDC A,CURVAL_HI
                MOV NUM_HI,A
                JC EV_ADD_OVF              ; past 65535
                RET
EV_ADD_OVF:     LJMP EV_OVF

EV_SUB:         CJNE A,#OP_SUB,EV_MUL
                LCALL SUB16
                RET

EV_MUL:         CJNE A,#OP_MUL,EV_DIV
                LCALL MUL16_16
                JC EV_MUL_OVF
                RET
EV_MUL_OVF:     LJMP EV_OVF

EV_DIV:         CJNE A,#OP_DIV,EV_MOD
                MOV A,CURVAL
                ORL A,CURVAL_HI
                JZ EV_DIV0
                MOV DIVISOR,CURVAL
                MOV DIVISOR_HI,CURVAL_HI
                LCALL DIV16                  ; NUM becomes the quotient
                RET

EV_MOD:         CJNE A,#OP_MOD,EV_POW
                MOV A,CURVAL
                ORL A,CURVAL_HI
                JZ EV_DIV0
                MOV DIVISOR,CURVAL
                MOV DIVISOR_HI,CURVAL_HI
                LCALL DIV16
                MOV NUM_LO,REMAIN
                MOV NUM_HI,REMAIN_HI
                RET

; x^y by repeated 16-bit multiplication, with an overflow check at every
; step. Zero and one are handled directly so a large exponent cannot create a
; pointless loop. For any base above one, overflow occurs within 16 products.
EV_POW:         CJNE A,#OP_POW,EV_LOGIC
                MOV A,CURVAL
                ORL A,CURVAL_HI
                JZ EV_POW_ONE              ; x^0 = 1
                MOV A,NUM_LO
                ORL A,NUM_HI
                JZ EV_POW_ZERO             ; 0^y = 0 for y > 0
                MOV A,NUM_HI
                JNZ EV_POW_GENERAL
                MOV A,NUM_LO
                CJNE A,#1,EV_POW_GENERAL
                SJMP EV_POW_ONE            ; 1^y = 1
EV_POW_ZERO:    MOV NUM_LO,#0
                MOV NUM_HI,#0
                RET
EV_POW_ONE:     MOV NUM_LO,#1
                MOV NUM_HI,#0
                RET
EV_POW_GENERAL: MOV OP1_LO,CURVAL         ; exponent countdown
                MOV OP1_HI,CURVAL_HI
                MOV CURVAL,NUM_LO          ; multiplier = original base
                MOV CURVAL_HI,NUM_HI
                MOV NUM_LO,#1
                MOV NUM_HI,#0
EV_POW_LOOP:    LCALL MUL16_16
                JC EV_POW_OVF
                MOV A,OP1_LO
                JNZ EV_POW_DEC_LO
                DEC OP1_HI
EV_POW_DEC_LO:  DEC OP1_LO
                MOV A,OP1_LO
                ORL A,OP1_HI
                JNZ EV_POW_LOOP
                RET
EV_POW_OVF:     LJMP EV_OVF

; The three error exits sit here, in the middle of EVALUATE, so that every
; conditional branch above and below can reach them with an 8-bit relative
; offset. Moving them to the end puts them out of range of the JC above.
EV_OVF:         MOV DPTR,#ERR_OVF
                LJMP ERR_EXIT
EV_DIV0:        MOV DPTR,#ERR_DIV0
                LJMP ERR_EXIT
EV_8BIT:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT

; Logical operations are 8-bit only, so both operands must fit in one byte.
EV_LOGIC:       MOV A,NUM_HI
                JNZ EV_8BIT
                MOV A,CURVAL_HI
                JNZ EV_8BIT
                MOV A,OPCODE
                CJNE A,#OP_AND,EV_L1
                MOV A,NUM_LO
                ANL A,CURVAL
                SJMP EV_LSTORE
EV_L1:          CJNE A,#OP_OR,EV_L2
                MOV A,NUM_LO
                ORL A,CURVAL
                SJMP EV_LSTORE
EV_L2:          CJNE A,#OP_XOR,EV_L3
                MOV A,NUM_LO
                XRL A,CURVAL
                SJMP EV_LSTORE
EV_L3:          CJNE A,#OP_NAND,EV_L4
                MOV A,NUM_LO
                ANL A,CURVAL
                CPL A
                SJMP EV_LSTORE
EV_L4:          CJNE A,#OP_NOR,EV_L5
                MOV A,NUM_LO
                ORL A,CURVAL
                CPL A
                SJMP EV_LSTORE
EV_L5:          MOV A,NUM_LO               ; XNOR
                XRL A,CURVAL
                CPL A
EV_LSTORE:      MOV NUM_LO,A
                MOV NUM_HI,#0
                RET

; CURVAL_HI:CURVAL = CURVAL_HI:CURVAL * 10 + digit in A.
; Carry = 1 means the value passed 65535.
APPEND_DIGIT:   MOV TMPA,A
                MOV A,CURVAL
                MOV B,#10
                MUL AB
                MOV TMPL,A                 ; low byte of low*10
                MOV TMPH,B                 ; high byte of low*10
                MOV A,CURVAL_HI
                MOV B,#10
                MUL AB
                MOV R2,B                   ; above 16 bits
                ADD A,TMPH
                JC AD_OVF
                MOV TMPB,A                 ; high byte before digit carry
                MOV A,R2
                JNZ AD_OVF
                MOV A,TMPL
                ADD A,TMPA
                MOV TMPL,A
                MOV A,TMPB
                ADDC A,#0
                JC AD_OVF
                MOV CURVAL,TMPL
                MOV CURVAL_HI,A
                INC DIGCNT
                CLR C
                RET
AD_OVF:         SETB C
                RET

; NUM = NUM * CURVAL. Carry = 1 if the product needs more than 16 bits.
; R2:R3:R4:R5 is the shifted 32-bit multiplicand; R6:R7 is the multiplier.
MUL16_16:       MOV A,NUM_LO
                MOV R2,A
                MOV A,NUM_HI
                MOV R3,A
                MOV A,CURVAL
                MOV R6,A
                MOV A,CURVAL_HI
                MOV R7,A
                MOV R4,#0
                MOV R5,#0
                MOV NUM_LO,#0
                MOV NUM_HI,#0
                MOV TMPL,#0
                MOV TMPH,#0
                MOV CNT1,#16
M16_LOOP:       MOV A,R6
                JNB ACC.0,M16_SHIFT
                MOV A,NUM_LO
                ADD A,R2
                MOV NUM_LO,A
                MOV A,NUM_HI
                ADDC A,R3
                MOV NUM_HI,A
                MOV A,TMPL
                ADDC A,R4
                MOV TMPL,A
                MOV A,TMPH
                ADDC A,R5
                MOV TMPH,A
                JC M16_OVF
M16_SHIFT:      CLR C
                MOV A,R2
                RLC A
                MOV R2,A
                MOV A,R3
                RLC A
                MOV R3,A
                MOV A,R4
                RLC A
                MOV R4,A
                MOV A,R5
                RLC A
                MOV R5,A
                CLR C
                MOV A,R7
                RRC A
                MOV R7,A
                MOV A,R6
                RRC A
                MOV R6,A
                DJNZ CNT1,M16_LOOP
                MOV A,TMPL
                JNZ M16_OVF
                MOV A,TMPH
                JNZ M16_OVF
                CLR C
                RET
M16_OVF:       SETB C
                RET

; NUM = NUM - CURVAL. A borrow gives the magnitude and sets F_NEG.
SUB16:         MOV A,NUM_LO
                CLR C
                SUBB A,CURVAL
                MOV TMPL,A
                MOV A,NUM_HI
                SUBB A,CURVAL_HI
                MOV TMPH,A
                JC SUB_NEG
                MOV NUM_LO,TMPL
                MOV NUM_HI,TMPH
                RET
SUB_NEG:        MOV A,CURVAL
                CLR C
                SUBB A,NUM_LO
                MOV TMPL,A
                MOV A,CURVAL_HI
                SUBB A,NUM_HI
                MOV TMPH,A
                MOV NUM_LO,TMPL
                MOV NUM_HI,TMPH
                SETB F_NEG
                RET

; NUM = NUM / DIVISOR, remainder in REMAIN_HI:REMAIN. Shift-and-subtract:
; quotient bits are shifted into the bottom of NUM as the dividend leaves the
; top. F_TMP keeps the seventeenth bit of the remainder so nothing is lost.
DIV16:          MOV REMAIN,#0
                MOV REMAIN_HI,#0
                MOV R2,#16
DIV_LOOP:       CLR C
                MOV A,NUM_LO
                RLC A
                MOV NUM_LO,A
                MOV A,NUM_HI
                RLC A
                MOV NUM_HI,A
                MOV A,REMAIN
                RLC A
                MOV REMAIN,A
                MOV A,REMAIN_HI
                RLC A
                MOV REMAIN_HI,A
                MOV F_TMP,C
                MOV A,REMAIN
                CLR C
                SUBB A,DIVISOR
                MOV TMPL,A
                MOV A,REMAIN_HI
                SUBB A,DIVISOR_HI
                MOV TMPH,A
                JNC DIV_SET                ; remainder was big enough
                JB F_TMP,DIV_SET           ; seventeenth bit set: still big
                SJMP DIV_NEXT
DIV_SET:        MOV REMAIN,TMPL
                MOV REMAIN_HI,TMPH
                ORL NUM_LO,#001H
DIV_NEXT:       DJNZ R2,DIV_LOOP
                RET

; A = floor(sqrt(NUM)). Subtracts the odd numbers 1, 3, 5, ... in turn;
; the count of successful subtractions is the root. NUM is destroyed.
SQRT16:         MOV R3,#0                  ; root so far
                MOV R4,#1                  ; next odd number, low byte
                MOV R5,#0                  ; next odd number, high byte
SQ_LOOP:        MOV A,NUM_LO
                CLR C
                SUBB A,R4
                MOV R6,A
                MOV A,NUM_HI
                SUBB A,R5
                JC SQ_DONE
                MOV NUM_HI,A
                MOV NUM_LO,R6
                INC R3
                MOV A,R4
                ADD A,#2
                MOV R4,A
                MOV A,R5
                ADDC A,#0
                MOV R5,A
                SJMP SQ_LOOP
SQ_DONE:        MOV A,R3
                RET

;===============================================================================
; OUTPUT BUFFER (the text that line 2 shows and scrolls)
;===============================================================================
OUT_RESET:      MOV OUT_LEN,#0
                RET

; Append the character in A. Silently ignored once the buffer is full.
OUT_CHAR:       MOV TMPB,A
                MOV A,OUT_LEN
                CJNE A,#OUT_MAX,OC_ROOM
                RET
OC_ROOM:        ADD A,#OUT_BUF
                MOV R0,A
                MOV A,TMPB
                MOV @R0,A
                INC OUT_LEN
                RET

; Append the zero-terminated code-memory string at DPTR.
OUT_STR:        CLR A
                MOVC A,@A+DPTR
                JZ OS_END
                LCALL OUT_CHAR
                INC DPTR
                SJMP OUT_STR
OS_END:         RET

; Append NUM_HI:NUM_LO in decimal. The digits come out least significant
; first, so they are collected in DIGBUF and then read back in reverse.
; NUM is destroyed by the repeated division.
OUT_DEC16:      MOV R0,#DIGBUF
                MOV CNT2,#0
OD_LOOP:        MOV DIVISOR,#10
                MOV DIVISOR_HI,#0
                LCALL DIV16
                MOV A,REMAIN
                ADD A,#'0'
                MOV @R0,A
                INC R0
                INC CNT2
                MOV A,NUM_LO
                ORL A,NUM_HI
                JNZ OD_LOOP
                MOV TMPA,CNT2
OD_OUT:         MOV A,TMPA
                DEC A
                MOV TMPA,A
                ADD A,#DIGBUF
                MOV R0,A
                MOV A,@R0
                LCALL OUT_CHAR
                DJNZ CNT2,OD_OUT
                RET

; Append the byte in A as two hexadecimal digits.
OUT_HEXB:       MOV TMPC,A
                SWAP A
                ANL A,#00FH
                LCALL OUT_NIB
                MOV A,TMPC
                ANL A,#00FH
                LCALL OUT_NIB
                RET
OUT_NIB:        MOV DPTR,#HEXTAB
                MOVC A,@A+DPTR
                LJMP OUT_CHAR

; Append the byte in A as eight binary digits, most significant first.
OUT_BINB:       MOV R2,#8
OB_LOOP:        RLC A
                MOV R3,A
                MOV A,#'0'
                JNC OB_PUT
                MOV A,#'1'
OB_PUT:         LCALL OUT_CHAR
                MOV A,R3
                DJNZ R2,OB_LOOP
                RET

; Build the answer text from ANS_HI:ANS_LO. FMT_MODE names ONE base and the
; answer is written in that base alone:
;   bit 2 = decimal (C4)   bit 0 = hexadecimal (C5)   bit 1 = binary (C3)
;
; Decimal is the human form, so it keeps the '-' sign and prints no leading
; zeros. Hexadecimal and binary are machine forms, so they print the TWO'S
; COMPLEMENT pattern at its full width - 16 bits for an arithmetic answer,
; 8 bits for a logic one - because a bit pattern with the leading zeros or the
; sign taken out of it is not the pattern the machine holds.
BUILD_ANS_TEXT: LCALL OUT_RESET
                MOV A,FMT_MODE
                JB  ACC.2,BAT_DEC
                JB  ACC.0,BAT_HEX
                SJMP BAT_BIN

BAT_DEC:        JNB F_ANSNEG,BAT_DECNUM
                MOV A,#'-'
                LCALL OUT_CHAR
BAT_DECNUM:     MOV NUM_LO,ANS_LO
                MOV NUM_HI,ANS_HI
                LJMP OUT_DEC16

BAT_HEX:        MOV DPTR,#TXT_HEX
                LCALL OUT_STR
                LCALL ANS_TWOS
                LCALL ANS_IS_8BIT
                JC  BAT_HEXLO              ; logic answer: two digits is all of it
                MOV A,NUM_HI
                LCALL OUT_HEXB
BAT_HEXLO:      MOV A,NUM_LO
                LJMP OUT_HEXB

BAT_BIN:        MOV DPTR,#TXT_BIN
                LCALL OUT_STR
                LCALL ANS_TWOS
                LCALL ANS_IS_8BIT
                JC  BAT_BINLO
                MOV A,NUM_HI
                LCALL OUT_BINB
BAT_BINLO:      MOV A,NUM_LO
                LJMP OUT_BINB

; ANS_HI:ANS_LO holds the MAGNITUDE and F_ANSNEG holds the sign, so the bit
; pattern a machine would hold has to be rebuilt here: two's complement is
; "invert every bit and add one", which is exactly CPL followed by ADD #1 with
; the carry taken up into the high byte. A positive answer is already its own
; pattern. Result in NUM_HI:NUM_LO.
ANS_TWOS:       MOV NUM_LO,ANS_LO
                MOV NUM_HI,ANS_HI
                JNB F_ANSNEG,ATW_DONE
                MOV A,NUM_LO
                CPL A
                ADD A,#1
                MOV NUM_LO,A
                MOV A,NUM_HI
                CPL A
                ADDC A,#0
                MOV NUM_HI,A
ATW_DONE:       RET

; Carry = 1 when the answer on screen came out of the B menu, i.e. it is one of
; the 8-bit logic results. OPCODE still holds the operation that produced it -
; NEW_LINE does not clear it until the next key arrives - so no extra state has
; to be stored. CJNE leaves A alone, so IS_LOGIC_OP still sees the opcode.
ANS_IS_8BIT:    MOV A,OPCODE
                CJNE A,#OP_NOT,AI8_BINARY  ; NOT is a prefix, not a binary op
                SETB C
                RET
AI8_BINARY:     LJMP IS_LOGIC_OP           ; carry = 1 for AND..XNOR

;===============================================================================
; SCROLLING ENGINE
;===============================================================================
; SCR_MAX is the largest window offset that still shows real text.
CALC_SCRMAX:    MOV A,OUT_LEN
                CLR C
                SUBB A,#LCD_COLS
                JNC CS_STORE
                CLR A
CS_STORE:       MOV SCR_MAX,A
                RET

; Draw the 16 characters starting at VIEW_POS on line 2, padding with spaces.
RENDER_OUT:     MOV A,#LINE2
                LCALL LCD_WCMD
                MOV A,VIEW_POS
                MOV R3,A                   ; index of the character to draw
                MOV R2,#LCD_COLS
RO_LOOP:        MOV A,R3
                CLR C
                SUBB A,OUT_LEN
                JC RO_TEXT                 ; still inside the text
                MOV A,#' '                 ; past the end: pad with a space
                SJMP RO_PUT
RO_TEXT:        LCALL GET_OUT_CHAR
RO_PUT:         LCALL LCD_WDATA
                INC R3
                DJNZ R2,RO_LOOP
                RET

; Return in A the character at index R3 of the scrolling answer text.
GET_OUT_CHAR:   MOV A,R3
                ADD A,#OUT_BUF
                MOV R0,A
                MOV A,@R0
                RET

; Scroll the output buffer using the mode the user chose in the C menu. The
; first screenful has already been drawn by the caller.
SCROLL_VIEW:    MOV A,SCR_MAX
                JZ SV_END                  ; everything already fits
                MOV A,SCR_MODE
                CJNE A,#SCR_MANUAL,SV_AUTO
                LCALL MANUAL_VIEW
                RET
SV_AUTO:        LCALL AUTO_VIEW
SV_END:         RET

; AUTO SCROLLING. The window steps right about every 250 ms and wraps around
; at the end. The keypad is polled between steps, so the first key press stops
; the scroll; that key is kept in PEND_KEY and used as normal input.
AUTO_VIEW:      MOV VIEW_POS,#0
AV_FRAME:       LCALL RENDER_OUT
                MOV R4,#5
AV_WAIT:        LCALL SCAN_ONCE
                JC AV_KEY
                MOV R5,#50
                LCALL DELAY_MS
                DJNZ R4,AV_WAIT
                MOV A,VIEW_POS
                CJNE A,SCR_MAX,AV_STEP
                MOV VIEW_POS,#0            ; reached the end, start again
                SJMP AV_FRAME
AV_STEP:        INC VIEW_POS
                SJMP AV_FRAME
AV_KEY:         LCALL FINISH_KEY
                MOV PEND_KEY,A
                RET

; MANUAL SCROLLING. D moves the window right, * moves it left, and any other
; key leaves the view and is used as normal input.
MANUAL_VIEW:    MOV VIEW_POS,#0
MV_FRAME:       LCALL RENDER_OUT
                LCALL GET_KEY
                CJNE A,#'D',MV_LEFT
                MOV A,VIEW_POS
                CJNE A,SCR_MAX,MV_RIGHT
                SJMP MV_FRAME              ; already at the end
MV_RIGHT:       INC VIEW_POS
                SJMP MV_FRAME
MV_LEFT:        CJNE A,#'*',MV_EXIT
                MOV A,VIEW_POS
                JZ MV_FRAME                ; already at the start
                DEC VIEW_POS
                SJMP MV_FRAME
MV_EXIT:        MOV PEND_KEY,A
                RET

;===============================================================================
; EQUATION BUFFER (the text that line 1 shows)
;===============================================================================
; Append the character in A. Carry = 1 means the buffer was full.
EQ_APPEND:      MOV TMPA,A
                MOV A,EQ_LEN
                CJNE A,#EQ_MAX,EA_ROOM
                SETB C
                RET
EA_ROOM:        ADD A,#EQ_BUF
                MOV R0,A
                MOV A,TMPA
                MOV @R0,A
                INC EQ_LEN
                CLR C
                RET

; Append the zero-terminated string at DPTR and record how long it was, so
; that the CLR key can remove the whole operator symbol in one press.
EQ_APPEND_STR:  MOV OPSYMLEN,#0
EAS_LOOP:       CLR A
                MOVC A,@A+DPTR
                JZ EAS_END
                LCALL EQ_APPEND
                JC EAS_FULL                ; buffer full, stop counting
                INC OPSYMLEN
                INC DPTR
                SJMP EAS_LOOP
EAS_END:        CLR C
                RET
EAS_FULL:       SETB C
                RET

; Insert the character in A at the front, shifting the rest right. Used by
; sqrt, 10^x and NOT so that the function reads in front of its operand.
EQ_PREPEND:     MOV TMPA,A
                MOV A,EQ_LEN
                CJNE A,#EQ_MAX,EP_ROOM
                SETB C
                RET
EP_ROOM:        ADD A,#EQ_BUF
                MOV R0,A                   ; R0 points one past the last byte
                MOV A,EQ_LEN
                MOV R1,A
                JZ EP_PUT
EP_MOVE:        DEC R0
                MOV A,@R0
                INC R0
                MOV @R0,A
                DEC R0
                DJNZ R1,EP_MOVE
EP_PUT:         MOV R0,#EQ_BUF
                MOV A,TMPA
                MOV @R0,A
                INC EQ_LEN
                CLR C
                RET

; Put "=<answer>" on the end of the equation, so a finished calculation reads as
; one statement on line 1: 1 + 1 = 2. The decimal form is built in OUT_BUF first,
; through the same OUT_DEC16 the answer line uses, and then copied across.
;
; DO_EQUALS has usually already put the '=' there, so the last character is
; checked before adding another. A prefix function has no '=' at all - the line
; reads "12" followed by the square symbol - and gains one here, which is why
; that case ends up as "12<sq> = 144".
;
; Returns carry = 0 when the whole answer reached line 1, carry = 1 when it did
; not fit. RESULT_EXIT needs to know, because it only leaves line 2 blank when
; line 1 is genuinely showing the result - the WHOLE of it, left edge included.
EQ_APPEND_ANS:  LCALL OUT_RESET            ; build the decimal form first
                JNB F_ANSNEG,EAA_POS
                MOV A,#'-'
                LCALL OUT_CHAR
EAA_POS:        MOV NUM_LO,ANS_LO          ; OUT_DEC16 consumes NUM, so reload it
                MOV NUM_HI,ANS_HI
                LCALL OUT_DEC16            ; uses R0 and R2 by way of DIV16
; Is an '=' still needed? DO_EQUALS writes " =", a prefix function writes
; neither character. R4 counts what is owed on that account - 2 or 0 - and one
; more is always owed on top: the space after the '=', which DO_EQUALS could not
; write because the answer did not exist yet. R4 is only touched once OUT_DEC16
; has finished with R0 and R2.
                MOV R4,#2
                MOV A,EQ_LEN
                JZ EAA_ROOM                ; empty line, so no '=' can be there
                ADD A,#EQ_BUF
                DEC A                      ; address of the last character
                MOV R1,A
                MOV A,@R1
                CJNE A,#'=',EAA_ROOM
                MOV R4,#0                  ; DO_EQUALS already wrote " ="
; All or nothing. Copying until the buffer fills would leave a TRUNCATED number
; on line 1 - "=13" where the answer was 135 - which is worse than not showing
; it there at all. So the whole thing is measured first, and if it will not fit
; the equation is left untouched and line 2 carries the answer instead.
;
; What it has to fit inside is EQ_WIN, the 15 columns line 1 can SHOW, and not
; EQ_MAX, the 20 bytes the buffer can hold. Anything longer than the window is
; drawn from its tail, and the left edge scrolls off with no key to bring it back
; - "204 AND 170 = 136" would appear as "4 AND 170 = 136". Two lines lose nothing
; by comparison: "204 AND 170 =" fits above, and 136 sits below it. Being the
; smaller of the two limits, EQ_WIN also keeps the appends inside the buffer.
EAA_ROOM:       MOV A,EQ_LEN
                ADD A,OUT_LEN
                ADD A,R4
                INC A                      ; the space between '=' and the answer
                CLR C
                SUBB A,#EQ_WIN
                JC EAA_FITS                ; total is inside the window
                JNZ EAA_NOFIT              ; total is past it
EAA_FITS:       MOV A,R4                   ; exactly EQ_WIN also fits
                JZ EAA_SPACE
                MOV A,#' '
                LCALL EQ_APPEND
                MOV A,#'='
                LCALL EQ_APPEND
EAA_SPACE:      MOV A,#' '                 ; "= 2", never "=2"
                LCALL EQ_APPEND
EAA_COPY0:      MOV R3,OUT_LEN
                MOV A,R3
                JZ EAA_NOFIT               ; nothing was built, nothing to show
                MOV R1,#OUT_BUF
EAA_COPY:       MOV A,@R1
                LCALL EQ_APPEND            ; uses R0 and TMPA, leaves R1 R2 R3
                INC R1
                DJNZ R3,EAA_COPY
                CLR C                      ; the whole answer is on line 1
                RET
EAA_NOFIT:      SETB C                     ; equation untouched, use line 2
                RET

; Draw line 1: the last 15 characters of the equation plus one trailing
; character, so a long expression scrolls itself and the newest key stays
; visible. Two ways in:
;   SHOW_EQUATION  ends with '_', the cursor, because more may still be typed
;   SHOW_EQ_FINAL  ends with a space - the calculation is over, and a cursor
;                  sitting after "1 + 1 = 2" would suggest it is not
; The character travels in R5, which nothing in this call tree touches:
; SHOW_EQUATION itself uses R0, R1, R3 and R4, and the LCD delays use R6 and R7.
SHOW_EQUATION:  MOV R5,#'_'
                SJMP SE_START
SHOW_EQ_FINAL:  MOV R5,#' '
SE_START:       MOV A,#LINE1
                LCALL LCD_WCMD
                MOV A,EQ_LEN
                MOV R3,A
                CLR C
                SUBB A,#EQ_WIN
                JC SE_FROM_ZERO
                MOV R1,A                   ; start offset
                MOV R3,#EQ_WIN
                SJMP SE_PAD
SE_FROM_ZERO:   MOV R1,#0
SE_PAD:         MOV A,#EQ_WIN
                CLR C
                SUBB A,R3
                MOV R4,A                   ; spaces needed after the cursor
                MOV A,R1
                ADD A,#EQ_BUF
                MOV R0,A
                MOV A,R3
                JZ SE_CURSOR
SE_WRITE:       MOV A,@R0
                LCALL LCD_WDATA
                INC R0
                DJNZ R3,SE_WRITE
SE_CURSOR:      MOV A,R5
                LCALL LCD_WDATA
                MOV A,R4
                JZ SE_DONE
                LCALL LCD_SPACES
SE_DONE:        RET

;===============================================================================
; SCREENS
;===============================================================================
; Fresh entry screen: the equation on line 1, the prompt on line 2.
FRESH_SCREEN:   MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                LCALL SHOW_EQUATION
                MOV DPTR,#MSG_BLANK
                LCALL SHOW_LINE2
                CLR  LED_RUN
                CLR  LED_ERROR
                RET

; Power-save screen. Deliberately the same two lines as the start-up screen, so
; the calculator has one "home" face the way a phone does.
SHOW_SLEEP:     MOV DPTR,#MSG_HOME1
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_HOME2
                LCALL SHOW_LINE2
                RET

WAKE_SCREEN:    LCALL SHOW_EQUATION
                MOV DPTR,#MSG_BLANK
                LCALL SHOW_LINE2
                RET

; Start-up banner, held for SPLASH_TIME half-seconds. Same screen as power save.
SPLASH:         MOV DPTR,#MSG_HOME1
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_HOME2
                LCALL SHOW_LINE2
                MOV R3,#SPLASH_TIME
SP_WAIT:        LCALL DELAY_500MS
                DJNZ R3,SP_WAIT
                RET

; Show an error: message on line 2, red LED blinks, orange LED off.
SHOW_ERROR:     LCALL SHOW_EQUATION        ; DPTR = error message
                LCALL OUT_RESET
                LCALL OUT_STR
                MOV VIEW_POS,#0
                LCALL CALC_SCRMAX
                LCALL RENDER_OUT
                CLR  LED_RUN
                LCALL ERROR_SIGNAL
                RET

; Print a zero-terminated code string on a line, then blank the rest of it.
SHOW_LINE1:     MOV A,#LINE1
                LCALL LCD_WCMD
                SJMP SHOW_TEXT
SHOW_LINE2:     MOV A,#LINE2
                LCALL LCD_WCMD
SHOW_TEXT:      MOV R2,#LCD_COLS
ST_NEXT:        CLR A
                MOVC A,@A+DPTR
                JZ ST_PAD
                LCALL LCD_WDATA
                INC DPTR
                DJNZ R2,ST_NEXT
                RET
ST_PAD:         MOV A,#' '
                LCALL LCD_WDATA
                DJNZ R2,ST_PAD
                RET

;===============================================================================
; DISPLAY DEMONSTRATIONS
;===============================================================================
; ONE-LINE / TWO-LINE STRING SCREEN            Topic 2, basic functions 1 and 2
; ---------------------------------------------------------------------------
; LINE_MODE says which of the two the C menu just asked for. The difference is
; made at the controller, not by leaving a row empty:
;
;   LMODE_1  function set with N = 0 (CMD_FUNC1). The HD44780 is now a ONE-line
;            display: it stops multiplexing the bottom row of the module, and
;            0C0H is no longer a legal cursor address. One string is written to
;            the single line that remains.
;   LMODE_2  function set with N = 1 (CMD_FUNC). Both rows are driven again and
;            a string is written to each of them.
;
; A function set does not touch display on/off or the entry mode, but some
; modules come back from the N change with them scrambled, so both are re-sent
; either way. CGRAM survives it, so the custom symbols still print.
;
; The screen is held until a key is pressed - deliberately SCAN_ONCE rather
; than GET_KEY, because GET_KEY would drop into the power-save screen after ten
; seconds and try to write a second line that, in one-line mode, is not there.
; On the way out the two-line function set is always restored: the calculator's
; own screen is an equation over an answer and needs both rows.
STRING_DEMO:    MOV A,LINE_MODE
                CJNE A,#LMODE_2,SD_ONE

SD_TWO:         MOV A,#CMD_FUNC            ; N = 1: two display lines
                LCALL SD_RECONFIG
                MOV DPTR,#MSG_2LINE_A
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_2LINE_B
                LCALL SHOW_LINE2
                SJMP SD_HOLD

; One line cannot hold the whole sum. "Example: 1 + 1 = 2" is eighteen characters
; against sixteen columns, and cropping it would throw away the answer, which is
; the point of the screen. So the one-line demonstration shows the sum up to the
; '=' - exactly sixteen - and swaps every second with an offer: press D and the
; same sum is redrawn across two rows, nothing hidden. Any other key leaves, the
; way this screen has always been left. LINE_MODE is not touched by pressing D;
; the C-menu choice stands, this is only a look at what will not fit on it.
SD_ONE:         MOV A,#CMD_FUNC1           ; N = 0: one display line only
                LCALL SD_RECONFIG
SD_1_SUM:       MOV DPTR,#MSG_1LINE        ; as much of the sum as fits
                LCALL SHOW_LINE1
                LCALL SD_WAIT
                JC SD_1_KEY
                MOV DPTR,#MSG_1MORE        ; then the way to see the rest
                LCALL SHOW_LINE1
                LCALL SD_WAIT
                JNC SD_1_SUM
SD_1_KEY:       LCALL FINISH_KEY
                CJNE A,#'D',SD_OUT
                SJMP SD_TWO                ; D: both rows, the whole sum visible

SD_HOLD:        LCALL SCAN_ONCE            ; hold the string until a key is hit
                JNC SD_HOLD
                LCALL FINISH_KEY
SD_OUT:         MOV A,#CMD_FUNC            ; the calculator always needs two lines
                LCALL SD_RECONFIG
                RET

; A second of waiting with the keypad watched throughout, so the two one-line
; frames alternate without making a key press feel slow. Carry set means a key
; went down and the caller still owes it a FINISH_KEY; carry clear means the
; second simply ran out. R4 and R5 are destroyed.
SD_WAIT:        MOV R4,#20                 ; 20 x 50 ms
SDW_TICK:       LCALL SCAN_ONCE
                JC SDW_KEY                 ; carry is already set for the caller
                MOV R5,#50
                LCALL DELAY_MS
                DJNZ R4,SDW_TICK
                CLR C
SDW_KEY:        RET

; Send the function set in A, then put the display and entry mode back the way
; LCD_INIT left them and clear the screen. A is destroyed.
SD_RECONFIG:    LCALL LCD_WCMD
                MOV A,#CMD_ON
                LCALL LCD_WCMD
                MOV A,#CMD_ENTRY
                LCALL LCD_WCMD
                MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                RET

; Joke screen: a fake error, a loading bar that fills up one block at a time,
; then the reveal. The bar and the faces are all custom characters, so this is
; still an animated pattern - it just happens to be a prank as well.
; The bar does not jump a whole block at a time. The block at the leading edge
; grows through all four custom heights first, so the fill looks continuous -
; that is what CH_BAR1, CH_BAR3 and CH_BAR5 are for. CNT1 counts whole blocks,
; CNT2 counts the four sub-steps within the one that is still growing.
JOKE_DEMO:      MOV DPTR,#MSG_PRANK1
                LCALL SHOW_LINE1
                MOV CNT1,#0                ; whole blocks filled so far
PD_STEP:        MOV CNT2,#0                ; how tall the leading block is, 0-3
PD_BAR:         MOV A,#LINE2
                LCALL LCD_WCMD
                MOV R2,#LCD_COLS
                MOV R3,#0
PD_CELL:        MOV A,R3
                CLR C
                SUBB A,CNT1
                JC PD_FULL                 ; behind the edge: full height
                JZ PD_EDGE                 ; at the edge: still growing
                MOV A,#' '                 ; ahead of the edge: empty
                SJMP PD_PUT
PD_EDGE:        MOV A,CNT2                 ; pick one of the four heights
                MOV DPTR,#BARTAB
                MOVC A,@A+DPTR
                SJMP PD_PUT
PD_FULL:        MOV A,#CH_BAR7
PD_PUT:         LCALL LCD_WDATA
                INC R3
                DJNZ R2,PD_CELL
                MOV R5,#30
                LCALL DELAY_MS
                INC CNT2
                MOV A,CNT2
                CJNE A,#4,PD_BAR           ; grow this block through all four
                INC CNT1
                MOV A,CNT1
                CJNE A,#17,PD_STEP         ; until all 16 blocks are filled
                MOV DPTR,#MSG_PRANK2       ; the reveal
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_PRANK3
                LCALL SHOW_LINE2
                LCALL GET_KEY              ; hold the reveal until a key is pressed
                RET

; The eight characters that were loaded into the LCD character generator.
;===============================================================================
; INDICATOR LEDS
;===============================================================================
; Error signature: the red LED blinks three times.
ERROR_SIGNAL:   MOV R3,#3
ES_LOOP:        SETB LED_ERROR
                MOV R5,#200
                LCALL DELAY_MS
                CLR  LED_ERROR
                MOV R5,#200
                LCALL DELAY_MS
                DJNZ R3,ES_LOOP
                RET

; Success signature: the green LED lights for about one second.
SUCCESS_SIGNAL: SETB LED_OK
                MOV R3,#2
SS_WAIT:        LCALL DELAY_500MS
                DJNZ R3,SS_WAIT
                CLR  LED_OK
                RET

;===============================================================================
; KEYPAD
;===============================================================================
; Return one debounced key press in A. A key that was already read by the
; scroll engine is handed back first.
GET_KEY:        MOV A,PEND_KEY
                JZ GK_WAIT
                MOV PEND_KEY,#0
                RET
GK_WAIT:        MOV IDLE_LO,#0
                MOV IDLE_HI,#0
GK_LOOP:        LCALL SCAN_ONCE
                JC GK_HIT
                MOV R5,#1
                LCALL DELAY_MS             ; about 1 ms per pass
                JB F_SLEEP,GK_LOOP         ; already asleep: just keep waiting
                MOV A,IDLE_LO
                ADD A,#1
                MOV IDLE_LO,A
                MOV A,IDLE_HI
                ADDC A,#0
                MOV IDLE_HI,A
                CJNE A,#IDLE_LIMIT_H,GK_LOOP
                MOV A,IDLE_LO
                CJNE A,#IDLE_LIMIT_L,GK_LOOP
                SETB F_SLEEP               ; idle too long: power save
                LCALL SHOW_SLEEP
                SJMP GK_LOOP
; Waking up. Like a phone, the calculator locks itself when it goes to sleep, so
; the password is asked for again before you get back in - and, also like a
; phone, you come back to exactly what was on the screen before.
GK_HIT:         LCALL FINISH_KEY
                JNB F_SLEEP,GK_DONE
                CLR F_SLEEP                ; the waking key is discarded
                MOV A,PW_STATE
                JNB ACC.7,GK_WAKE          ; password switched off: just wake up
                LCALL EQ_PARK              ; the lock screen is about to use EQ_BUF
                LCALL PW_LOCK
                LCALL EQ_UNPARK
GK_WAKE:        LCALL WAKE_SCREEN
                SJMP GK_WAIT
GK_DONE:        RET

; Park the equation out of the way of the lock screen, and put it back again.
; PW_LOCK stops accepting digits at four, so EQ_BUF[0..3] and EQ_LEN are the only
; things it can damage - five bytes, which is exactly the size of DIGBUF.
EQ_PARK:        MOV EQ_PARK_LEN,EQ_LEN
                MOV R0,#EQ_BUF
                MOV R1,#EQ_PARK_BUF
                SJMP EQ_MOVE4
EQ_UNPARK:      MOV EQ_LEN,EQ_PARK_LEN
                MOV R0,#EQ_PARK_BUF
                MOV R1,#EQ_BUF
EQ_MOVE4:       MOV R2,#4
EQM_LOOP:       MOV A,@R0
                MOV @R1,A
                INC R0
                INC R1
                DJNZ R2,EQM_LOOP
                RET

; Debounce, wait for the release, then turn the key index in B into ASCII.
FINISH_KEY:     MOV R5,#20
                LCALL DELAY_MS
FK_RELEASE:     MOV KEY_BUS,#KEY_IDLE
                NOP
                MOV A,KEY_BUS
                ANL A,#0F0H
                CJNE A,#0F0H,FK_RELEASE
                MOV R5,#20
                LCALL DELAY_MS
                MOV A,B
                MOV DPTR,#KEYMAP
                MOVC A,@A+DPTR
                RET

; Scan all four rows once. Carry = 1 with the key index in B, else carry = 0.
SCAN_ONCE:      MOV R1,#0
                MOV B,#0FEH
SO_ROW:         MOV A,B
                ORL A,#0F0H
                MOV KEY_BUS,A
                NOP
                MOV A,KEY_BUS
                ANL A,#0F0H
                CJNE A,#0F0H,SO_HIT
                MOV A,B
                RL A
                MOV B,A
                INC R1
                CJNE R1,#4,SO_ROW
                CLR C
                RET
SO_HIT:         SWAP A
                ANL A,#00FH
                MOV R0,#0
                JNB ACC.0,SO_FOUND
                INC R0
                JNB ACC.1,SO_FOUND
                INC R0
                JNB ACC.2,SO_FOUND
                INC R0
                JNB ACC.3,SO_FOUND
                CLR C
                RET
SO_FOUND:       MOV A,R1
                RL A
                RL A
                ADD A,R0
                MOV B,A
                SETB C
                RET

;===============================================================================
; LCD DRIVER
;===============================================================================
; P1 is the LCD data bus, so it starts as an output holding 0.
; P2 must be written 1 before the keypad columns can be read back (Ch3a).
; P0 is left alone - nothing is connected to it.
; P3 carries the indicators AND the LCD control lines. All four indicators are
; active HIGH, so a single 0 covers the lot:
;   bits 0-3  LEDs      -> 0 = off
;   bit  4    unused
;   bits 5-7  RS, RW, E -> 0 = LCD control lines idle
PORT_INIT:      MOV LCD_BUS,#000H
                MOV KEY_BUS,#0FFH
                MOV P3,#000H
                RET

LCD_INIT:       MOV R5,#20
                LCALL DELAY_MS
                MOV A,#CMD_FUNC
                LCALL LCD_WCMD
                MOV A,#CMD_FUNC
                LCALL LCD_WCMD
                MOV A,#CMD_FUNC
                LCALL LCD_WCMD
                MOV A,#CMD_ON
                LCALL LCD_WCMD
                MOV A,#CMD_ENTRY
                LCALL LCD_WCMD
                MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                RET

; Load the eight user-defined characters into the LCD character generator.
LCD_CGRAM:      MOV A,#CMD_CGRAM
                LCALL LCD_WCMD
                MOV DPTR,#CG_DATA
                MOV R2,#64
CG_LOOP:        CLR A
                MOVC A,@A+DPTR
                LCALL LCD_WDATA
                INC DPTR
                DJNZ R2,CG_LOOP
                MOV A,#LINE1               ; leave CGRAM, back to the screen
                LCALL LCD_WCMD
                RET

LCD_WCMD:       MOV LCD_BUS,A
                CLR LCD_RS
                CLR LCD_RW
                SETB LCD_EN
                NOP
                NOP
                CLR LCD_EN
                LCALL DELAY_2MS
                RET

LCD_WDATA:      MOV LCD_BUS,A
                SETB LCD_RS
                CLR LCD_RW
                SETB LCD_EN
                NOP
                NOP
                CLR LCD_EN
                LCALL DELAY_50US
                RET

; Write R4 spaces.
LCD_SPACES:     MOV A,#' '
                LCALL LCD_WDATA
                DJNZ R4,LCD_SPACES
                RET

;===============================================================================
; DELAYS
;===============================================================================
DELAY_50US:     MOV R7,#US50_LOOPS
D50_LOOP:       DJNZ R7,D50_LOOP
                RET

DELAY_2MS:      MOV R6,#MS2_LOOPS
D2_OUT:         MOV R7,#US50_LOOPS
D2_IN:          DJNZ R7,D2_IN
                DJNZ R6,D2_OUT
                RET

; R5 milliseconds. R5, R6 and R7 are destroyed.
DELAY_MS:       MOV R6,#MS_LOOPS
DMS_OUT:        MOV R7,#US50_LOOPS
DMS_IN:         DJNZ R7,DMS_IN
                DJNZ R6,DMS_OUT
                DJNZ R5,DELAY_MS
                RET

DELAY_500MS:    MOV R5,#250
                LCALL DELAY_MS
                MOV R5,#250
                LCALL DELAY_MS
                RET

;===============================================================================
; TABLES
;===============================================================================
KEYMAP:         DB '123A'
                DB '456B'
                DB '789C'
                DB '*0#D'

HEXTAB:         DB '0123456789ABCDEF'

; The four bar heights, low to high, for the growing edge of the loading bar.
BARTAB:         DB CH_BAR1,CH_BAR3,CH_BAR5,CH_BAR7

; Eight user-defined characters, five bits wide and eight rows tall.
CG_DATA:
                DB 003H,002H,002H,012H,00AH,00AH,004H,000H   ; 0 square root
                DB 018H,004H,008H,01CH,000H,000H,000H,000H   ; 1 superscript 2
                DB 000H,000H,000H,000H,000H,000H,000H,01FH   ; 2 bar, 1 row
                DB 000H,000H,000H,000H,000H,01FH,01FH,01FH   ; 3 bar, 3 rows
                DB 000H,000H,000H,01FH,01FH,01FH,01FH,01FH   ; 4 bar, 5 rows
                DB 000H,01FH,01FH,01FH,01FH,01FH,01FH,01FH   ; 5 bar, 7 rows
                DB 000H,00AH,00AH,000H,011H,00EH,000H,000H   ; 6 smiling face
                DB 000H,00AH,01FH,01FH,00EH,004H,000H,000H   ; 7 heart

;===============================================================================
; OPERATOR SYMBOLS (printed on line 1; CLR removes the whole symbol)
;===============================================================================
; Binary operators carry their own spaces, so a finished sum reads as words with
; gaps in them - "1 + 1 = 2", "204 AND 170 = 136" - rather than "1+1=2". The
; matching space in front of the '=' is written by DO_EQUALS and the one after it
; by EQ_APPEND_ANS.
SYM_ADD:        DB ' + ',0
SYM_SUB:        DB ' - ',0
SYM_MUL:        DB ' x ',0
SYM_DIV:        DB ' / ',0
SYM_POW:        DB ' ^ ',0
SYM_MOD:        DB ' % ',0
; A LEADING + or - is a sign, not an operator, so it hugs the digits: "-12", not
; " - 12". SB_PREFIX swaps to these two when it turns the key into OP_POS/OP_NEG.
SYM_POS:        DB '+',0
SYM_NEG:        DB '-',0
SYM_AND:        DB ' AND ',0
SYM_OR:         DB ' OR ',0
SYM_XOR:        DB ' XOR ',0
SYM_NAND:       DB ' NAND ',0
SYM_NOR:        DB ' NOR ',0
SYM_XNOR:       DB ' XNOR ',0
SYM_SQUARE:     DB CH_SQ2,0
SYM_SQRT:       DB CH_SQRT,0
SYM_TENPOW:     DB '10^',0
SYM_NOT:        DB 'NOT ',0

;===============================================================================
; MESSAGES
;===============================================================================
; The one "home" screen, shown both at start-up and in power save.
MSG_HOME1:      DB '  ',CH_SMILE,' Group A ',CH_SMILE,0
MSG_HOME2:      DB '   Calculator ',CH_HEART,0
MSG_WAIT:       DB 'Computing...',0
MSG_BLANK:      DB 0                 ; empty: SHOW_TEXT pads the whole line
MSG_CLEARED:    DB 'Cleared',0

MSG_A1:         DB 'A: Math   *< D>',0
MSG_B1:         DB 'B: Logic  *< D>',0
MSG_C1:         DB 'C: Menu   *< D>',0

; The three option lists. Each is one long line scrolled through the 16-character
; window on line 2 by MENU_SCROLL, with the title and the scroll hint parked on
; line 1. There is no terminating 0 - RENDER_SCROLL stops after the length, and
; the lengths are constants up with the other EQUs because this assembler will
; not evaluate '$-LABEL'.
;
; The options are written as a numbered list - "1. +" not "1+" - because
; crammed together they were unreadable: the old B menu line was literally
; "4NAN5NOR6XNR7NOT". Count the characters if you edit any of these and update
; the matching EQU, or the window will run off the end or hide the last option.

;                 1. +   2. -   3. x   4. /   5. x^y   6. %   7. [2]   = 49
;                 8. [sqrt]x   9. 10^x                                 = 18  -> 67
AMENU_TEXT:     DB '1. +   2. -   3. x   4. /   5. x^y   6. %   7. x',CH_SQ2
                DB '   8. ',CH_SQRT,'x   9. 10^x'

;                 1. AND   2. OR   3. XOR   4. NAND   5. NOR          = 45
;                 6. XNOR   7. NOT                                    = 16  -> 61
BMENU_TEXT:     DB '1. AND   2. OR   3. XOR   4. NAND   5. NOR   '
                DB '6. XNOR   7. NOT'

;                 Scroll: 1. Manual   2. Auto   Base: 3. Bin   4. Dec  = 51
;                    5. Hex   6. Lock now   7. Prank   8. Password    = 48
;    9. Display one line   0. Display two lines   C. Exit             = 55 -> 154
CMENU_TEXT:     DB 'Scroll: 1. Manual   2. Auto   Base: 3. Bin   4. Dec'
                DB '   5. Hex   6. Lock now   7. Prank   8. Password'
                DB '   9. Display one line   0. Display two lines   C. Exit'

MSG_SCR1:       DB 'Scroll: MANUAL',0
MSG_SCR2:       DB 'Scroll: AUTO',0
MSG_BASEBIN:    DB 'Base: BINARY',0
MSG_BASEDEC:    DB 'Base: DECIMAL',0
MSG_BASEHEX:    DB 'Base: HEX',0

; The two string screens. Each is at most 16 characters, the width of the
; module, and each mixes letters, digits and symbols so that "a string of
; characters OR symbols" is answered by the same screen. CH_SQRT, CH_SQ2,
; CH_HEART and CH_SMILE come out of CGRAM, so the custom symbols are on show
; too. Keep them at 16 or fewer - SHOW_TEXT pads the rest of the line, but a
; longer string would simply be cut off at the edge of the screen.
; The one-line and two-line demonstrations show the SAME sum, laid out the way
; the C-menu choice they belong to lays out every answer from now on. That is the
; whole point of the pair: 9 puts the finished sum on a single row, 0 splits it
; across two.
;
; "Example: " spends nine of the sixteen columns before the sum even starts, so
; "Example: 1 + 1 = 2" runs to 18 and the two characters that fall off the
; right-hand edge are " 2" - the answer, the one thing this screen exists to
; show. The one-line screen therefore stops after the '=', at exactly 16, and
; offers MSG_1MORE instead of cropping anything: press D and STRING_DEMO redraws
; the same sum over both rows, where all of it is readable.
;                 Example: 1 + 1 =   = 16, the full width of the line
MSG_1LINE:      DB 'Example: 1 + 1 =',0
;                 Press D: 2 lines   = 16, exactly as wide as the line above
MSG_1MORE:      DB 'Press D: 2 lines',0
;                 Example: 1 + 1 =   = 16, the full width of the line
MSG_2LINE_A:    DB 'Example: 1 + 1 =',0
;                 2   = 1
MSG_2LINE_B:    DB '2',0

MSG_PRANKON:    DB 'Prank: ON',0
MSG_PRANKOFF:   DB 'Prank: OFF',0

MSG_PRANK1:     DB '!! SYSTEM ERROR',0
MSG_PRANK2:     DB 'GOTCHA!  ',CH_SMILE,CH_HEART,0
MSG_PRANK3:     DB 'Just kidding :)',0

MSG_PW1:        DB 'ENTER PASSWORD',0
MSG_PWBAD:      DB 'WRONG PASSWORD',0
MSG_PWOK:       DB 'ACCESS GRANTED',0
MSG_WELCOME:    DB 'WELCOME BACK ',CH_HEART,0
MSG_PWON:       DB 'Password: ON',0
MSG_PWOFF:      DB 'Password: OFF',0
MSG_PWDIS:      DB 'Password is OFF',0
MSG_PWLOCK:     DB 'TOO MANY TRIES',0
MSG_PWWAIT:     DB 'Wait ',0
PW_CODE:        DB '1234'            ; the password - change it here

TXT_HEX:        DB 'h',0
TXT_BIN:        DB 'b',0

;===============================================================================
; ERROR MESSAGES (each one also blinks the red LED three times)
;===============================================================================
ERR_RANGE:      DB 'ERR RANGE >65535',0
ERR_DIV0:       DB 'ERR DIVIDE BY 0',0
ERR_SYNTAX:     DB 'ERR SYNTAX',0
ERR_OVF:        DB 'ERR OVERFLOW',0
ERR_8BIT:       DB 'ERR 8-BIT ONLY',0
ERR_NEGANS:     DB 'ERR ANS IS NEG',0
ERR_KEY:        DB 'ERR KEY',0
ERR_LINEFULL:   DB 'ERR LINE FULL',0

                END

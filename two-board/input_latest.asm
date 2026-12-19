;===============================================================================
; UGEA2633 MICROPROCESSOR & MICROCONTROLLER SYSTEM       June 2026 Session
; PART 1 TOPIC 1 - CALCULATOR (INPUT & COMPUTING)        Part 2 sending board
;-------------------------------------------------------------------------------
; Target : AT89S52, 11.0592 MHz, MCU 8051 IDE assembler
;
; This board owns the keypad and does ALL the arithmetic. It has no LCD: every
; character it wants seen is sent down one wire to the Topic 2 display board,
; which puts it on the screen. The equation goes across as it is typed, and the
; answer goes across once this board has worked it out.
;
; THE LINK ---------------------------------------------------------------------
; TWO wires, one each way. The second one is what makes the password lock and
; the power-save screen behave the way the user manual describes.
;
;   this board pin 11 (TxD, P3.1)  ---->  display board pin 10 (RxD, P3.0)
;   this board pin 10 (RxD, P3.0)  <----  display board pin 11 (TxD, P3.1)
;
; The two boards also need their grounds joined.
;
; The forward wire carries the equation and the answer. The BACK wire carries
; two bytes and nothing else: "I am locked or asleep" and "I am back". The
; display board owns the password screen and the ten-second power save, so it
; is the only board that knows when the screen no longer belongs to the
; calculator - and without the back wire this board carries on treating the
; keypad as its own. That is what used to make the two drift apart: the four
; password digits were counted here as a number being typed, and the key that
; woke the display was ALSO taken as input, so the manual's promise that "your
; expression is exactly where you left it" could not be kept.
;
; With the back wire, HOLD_SEND forwards every key while the display is locked
; and changes nothing here, and POLL_LINK abandons any open menu the moment the
; display goes to sleep - which is the manual's "a menu left idle for ten
; seconds is abandoned and nothing is applied", implemented without a second
; ten-second timer on this board.
;
; 9600 baud, 8 data bits, no parity, 1 stop bit. BOTH boards must run an
; 11.0592 MHz crystal - 0FDH below is the timer 1 reload that divides that clock
; to 9600. On a 12 MHz crystal it gives about 8929 baud, 7 % out, and every
; character arrives corrupted.
;
; Wiring ----------------------------------------------------------------------
; Keypad drive lines  P1.0..P1.3  pins 1-4     (C1..C4 on the circuit diagram)
; Keypad sense lines  P1.4..P1.7  pins 5-8     (R1..R4 on the circuit diagram)
; Serial out          P3.1 TxD    pin 11       to the display board's pin 10
; Serial in           P3.0 RxD    pin 10       from the display board's pin 11
; Diagnostic LEDs     P0.0..P0.7  pins 32-39   the last key code; not wired
; Reset button        pin 9
; Crystal             pins 18, 19    GND pin 20    VCC pins 31 and 40
;
; P2 and the rest of P3 are unused. P0 is left unconnected on this board - the
; program writes the last key code to it anyway, so eight diagnostic LEDs can be
; added later without changing a line. P0 is true open drain, so each pin would
; then need a 10k pull-up to +5V.
;
;===============================================================================
; KEYPAD
;-------------------------------------------------------------------------------
;      +-----+-----+-----+-----+
;      |  1  |  2  |  3  |  A  |   A = ARITHMETIC menu
;      +-----+-----+-----+-----+
;      |  4  |  5  |  6  |  B  |   B = LOGIC menu
;      +-----+-----+-----+-----+
;      |  7  |  8  |  9  |  C  |   C = open the DISPLAY board's own menu
;      +-----+-----+-----+-----+
;      |  *  |  0  |  #  |  D  |   * = CLR one character   # = equals
;      +-----+-----+-----+-----+   D = Ans (recall the last answer)
;
; A menu (press A, then a number)
;   1 = +        2 = -        3 = x        4 = /        5 = x^y  (higher power)
;   6 = %  (mod) 7 = x2 (square)           8 = sqrt x   9 = 10^x (power of ten)
; While a menu is open * and D scroll the option list, so the way OUT of a menu
; without choosing anything is to press its own letter again - A closes the A
; menu, B the B menu, C the C menu - or any other key that is not on the list.
;
; B menu (press B, then a number) - 8-bit: both operands must be 0..255.
; Numbers are always TYPED to the full 16-bit range; it is this menu that
; refuses one that is too wide, and it says so straight away rather than
; waiting for '='.
;   1 = AND      2 = OR       3 = XOR      4 = NAND     5 = NOR
;   6 = XNOR     7 = NOT (unary, runs immediately)
;
; All three menus are shown ON THE DISPLAY BOARD in the layout the user manual
; specifies: a TITLE on line 1 - "A: Math   *< D>" - and the option list on
; line 2, where it scrolls through the sixteen-character window. In MANUAL mode
; * and D step the list; in AUTO it marches past by itself. Any key that is not
; a listed option closes the menu, and closing it puts the equation back on
; line 1 exactly as it was.
;
; ONCE AN ANSWER IS ON SCREEN, * and D become the scroll keys for it, and C
; opens the display board's menu. The next digit or operator starts a new sum.
;
; An operator pressed on an EMPTY line:
;   + -       are read as a sign, so -12 still means minus twelve
;   x / % ^   and every logic operation chain from the last answer, exactly like
;             a scientific calculator turning a leading "x" into "Ans x"
;   x2 sqrt   become prefixes and wait for the number, so sqrt 2 # works
;   10^x NOT
;
;===============================================================================
; FEATURE MAP (Topic 1)
;-------------------------------------------------------------------------------
;   4 x 4 keypad input .................... GET_KEY / SCAN_ONCE / KEYMAP
;   Basic 1: + - x / with 16-bit results .. EVALUATE, MUL16_16, DIV16
;            operands 0..65535 ............ APPEND_DIGIT (ERR RANGE past 65535)
;   Basic 2: 8-bit AND / XOR / OR ......... EVALUATE (plus NAND NOR XNOR NOT)
;            operands 0..255 .............. IS_LOGIC_OP guards SET_BINARY and
;                                           DO_ANS; EVALUATE rechecks
;   Extra 1: error detection .............. ERR OVERFLOW / DIVIDE BY 0 / SYNTAX
;                                           / RANGE / 8-BIT ONLY / LINE FULL
;   Extra 2: square and square root ....... DO_SQUARE, DO_SQRT, SQRT16
;   Extra 3: power of ten 10^x ............ DO_TENPOW
;   Extra 4: higher power x^y ............. EVALUATE (OP_POW)
;   Extra 5: modulus, NOT/NAND/NOR/XNOR, Ans chaining, and answers in decimal,
;            hexadecimal and binary at once
;
; That last one is what makes the display board's scrolling worth watching:
; 255 x 255 with the bases switched on sends "65025 hFE01 b1111111000000001",
; thirty characters through a sixteen-character window.
;
;===============================================================================
; WHAT GETS SENT
;-------------------------------------------------------------------------------
; The framing the display board expects. Nothing here needs a reply - the wire
; runs one way and this board never listens.
;
;   002H            start a new equation, clear the screen
;   printable ASCII append to the equation, shown as it is typed
;   007H <byte>     the byte after it is TEXT whatever its value. This is how
;                   the CGRAM square-root and superscript-two characters, which
;                   live at 008H and 009H, travel down a wire whose low codes
;                   are otherwise commands
;   008H            rub out the last equation character
;   '='             end of the equation
;   003H .. 00DH    the result, as text, between those two bytes
;   005H .. 006H    a plain NOTE for line 2 only, leaving line 1 alone. Used for
;                   the one-line confirmations - "Scroll: AUTO", "Cleared"
;   004H .. 00BH .. 006H   a MENU: title, separator, option list. The title goes
;                   on line 1 and the list scrolls on line 2
;   012H            the menu is closed - put the equation back on line 1
;   01BH / 01CH     line 2 prompt: "Enter number" / "Enter 2nd value"
;   00EH / 00FH     scroll the line-2 window left / right
;
; ... and coming BACK, on the second wire:
;
;   001H            the display board is locked or asleep. Keys still go across,
;                   because they are the password, but nothing here may change
;   002H            it is back. Resume; any open menu is abandoned
;
; A full exchange for 12 + 34:
;   002H  '1' '2' '+' '3' '4'  '='  003H '4' '6' 00DH
;
; Errors are sent the same way as answers: 003H, "ERR DIVIDE BY 0", 00DH. The
; display board notices the "ERR" and lights its red LED - no extra byte needed.
;
;===============================================================================
; COURSE CONFORMANCE
;-------------------------------------------------------------------------------
;   ORG 0000H / LJMP MAIN / ORG 0030H ... END .. Ch2a directives
;   A-F hex immediates always written with a leading 0 (#0FFH, not #FFH)
;   every SUBB has CLR C in front of it, because 8051 has no plain SUB
;   PUSH / POP use direct addressing (PUSH ACC, never PUSH A)
;   only @R0 and @R1 are used as pointers, never @R2..@R7
;   only register bank 0 is used, so the stack at 08H cannot collide with it
;   no interrupts are used, so all five vectors are left as a bare RETI
;   LCALL throughout rather than ACALL, which cannot leave its own 2K page
;===============================================================================

KEY_BUS        EQU P1
KEY_IDLE       EQU 0F0H

; Serial ----------------------------------------------------------------------
SER_RELOAD     EQU 0FDH           ; 9600 baud from 11.0592 MHz, SMOD = 0
SER_TMOD       EQU 021H           ; timer 1 mode 2 for the baud rate, and timer 0
                                  ; mode 1 free-running for the idle timing
; UART mode 1 with REN = 1. The receiver is on for the back wire only: the
; display board sends exactly two bytes on it, "locked" and "open". They are
; picked up by polling RI in POLL_LINK rather than by an interrupt, so this
; board still uses no interrupts at all - the two bytes are seconds apart and
; RI holds the last one until it is read, so nothing can be missed.
SER_SCON       EQU 050H

; Protocol bytes --------------------------------------------------------------
TX_START       EQU 002H
TX_RESULT      EQU 003H
TX_MENU1       EQU 004H           ; menu: title follows
TX_NOTE1       EQU 005H           ; plain note: line-2 text follows
TX_NOTE2       EQU 006H           ; end of a note or a menu
TX_LIT         EQU 007H           ; the NEXT byte is text, whatever its value
TX_BACK        EQU 008H
TX_MSEP        EQU 00BH           ; menu: end of the title, list follows
TX_CLEAR       EQU 00CH           ; clear everything, show the home screen
TX_END         EQU 00DH
TX_SCRL        EQU 00EH
TX_SCRR        EQU 00FH
TX_MCLOSE      EQU 012H           ; the menu is closed, restore line 1
; 01BH and 01CH used to ask for "Enter number" and "Enter 2nd value" on line 2.
; They are gone. After "12+" the next press is not necessarily a value - it can
; be another operator, CLR, a menu or Ans - so the screen was stating something
; that was not true. A real calculator shows the expression and waits. The
; display board still accepts both bytes, but nothing sends them any more.

; Coming back the other way, on the second wire.
BK_HOLD        EQU 001H           ; the display board is locked or asleep
BK_RUN         EQU 002H           ; it is back; resume exactly as we were
BK_CLEAR       EQU 003H           ; it is back FROM A PASSWORD; start a new line

; The two CGRAM characters that appear in the equation and in the A menu. They
; are the display board's codes, sent behind TX_LIT because their values would
; otherwise be read as commands. Keep these in step with CH_SQRT and CH_SQ2 on
; that board.
CH_SQRT        EQU 008H
CH_SQ2         EQU 009H
; The display-only half of the C menu, forwarded one byte per choice. The three
; number bases are NOT here: they change how the answer text is built, and this
; board builds it, so C 3 / C 4 / C 5 are applied locally in FMT_TOGGLE.
TX_MANUAL      EQU 010H           ; C 1
TX_AUTO        EQU 011H           ; C 2
; How a finished sum is laid out. TWO ROWS IS THE DEFAULT - the equation on
; line 1 and the answer on line 2 - and C A switches to the one-row form, where
; a short answer is merged onto the end of the equation. Nothing is sent at
; start-up: the display board also starts in the two-row form, so the two agree
; without a byte having to arrive.
TX_ROWS1       EQU 013H           ; C A - one row: "12+34= 46"
TX_ROWS2       EQU 014H           ; C A - two rows, the default
PW_LOCK_SECS   EQU 5              ; cooling-off seconds after three wrong tries

; POWER SAVE IS TIMED HERE, not on the display board, and that is deliberate.
;
; Timer 0 free-runs as a plain 16-bit counter, so TF0 comes up every 65536
; machine cycles - 71.1 ms at 11.0592 MHz. 352 of those is a little over 25
; seconds.
;
; The display board's own timer is switched off (its TICK_IDLE returns at once),
; so this is the only one counting and it can have the full thirty seconds the
; user asked for. Whichever board notices the idle time has to be the one that
; owns what happens next: the key that wakes the screen must not also be typed,
; and the password must be asked for - and only the board with the keypad can do
; either. Letting the display board win the race is what made pressing 1 on the
; home screen print a 1 instead of asking for the password.
;
; 71.11 ms per tick, so thirty seconds is 30 / 0.07111 = 422 ticks = 01A6H.
IDLE_LIMIT_H   EQU 001H           ; 01A6H = 422 ticks, about 30 seconds
IDLE_LIMIT_L   EQU 0A6H
TX_LOCK        EQU 015H           ; C 6 - retired, the lock screen runs here now
TX_PWTOG       EQU 017H           ; C 8
TX_LINE1       EQU 018H           ; C 9
TX_LINE2       EQU 019H           ; C 0
TX_JOKE        EQU 01AH           ; the prank, in place of an answer
; The ORANGE LED, driven from here during the password lockout.
;
; The manual has always said orange gives one blink per second of the cooling-off
; period. That used to work because the display board ran the lockout itself, in
; PW_SERVE, and could reach its own P2.1. The lock moved to this board with the
; keypad, and the LED did not come with it - so the countdown appeared on the
; screen with the LED dark. This board has no LED of its own to use; it has to
; ask, and these are the two bytes that ask.
TX_WAITON      EQU 01DH           ; orange on
TX_WAITOFF     EQU 01EH           ; orange off
; The RED LED, for the other half of what red means: "the password you just
; typed was wrong".
;
; Red is the ANY-ERROR light, and a refused password is an error - but it never
; reached the display board. Every other error is a RESULT beginning "ERR", and
; that board lights red by reading those three letters off the front of it. The
; refusal is not a result: the lock screen runs here and goes across as a menu,
; so there was nothing for IS_ERROR to recognise and red stayed dark through
; every wrong attempt.
;
; ONE BYTE AND ONE BLINK. Red flashes once and goes out, which is what it does
; for every other error - it is a signature you read as it happens, not a state
; left behind afterwards. It lasts a second, the same as the green one, so the
; two read as a pair. The blink is sent BEFORE the refusal screen and given a
; quiet second to happen in, so the display board is listening again by the time
; that screen goes across; see PWE_STORE.
TX_BADPW       EQU 016H           ; one red blink - that attempt was wrong
; And the GREEN one, for the opposite case: the password was right. The display
; board blinks green on ITS own unlock, but the lock screen runs over here now,
; so it has to be asked. Sent with ACCESS GRANTED still on the screen.
TX_OKLED       EQU 01FH           ; one green flash - the password was accepted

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
OP_LOGIC_CNT   EQU 6              ; how many opcodes OP_AND..OP_XNOR spans
OP_POS         EQU 13             ; prefix positive sign
OP_NEG         EQU 14             ; prefix negative sign
OP_SQUARE      EQU 15
OP_SQRT        EQU 16
OP_TENPOW      EQU 17
OP_NOT         EQU 18
OP_PREFIX_END  EQU 19             ; first opcode after the prefix range

; The menu lists at the end of this file need no hand-counted length: they are
; sent with TX_STR, which stops at the terminating 0, and the display board
; measures what it received. Edit them freely.

EQ_MAX         EQU 20             ; characters allowed on the equation line

; HOW WIDE THE HEX AND BINARY ANSWERS ARE.
;
; The width is not a setting any more - it follows the OPERATION, because that
; is what the assignment brief asks for:
;
;   "arithmetic ... able to show results up to 16-bits"   -> 16 binary digits
;                                                            4 hex digits
;   "8-bit logical operations (AND, XOR, OR)"             ->  8 binary digits
;                                                            2 hex digits
;
; One hex digit is four bits, so four of them ARE the sixteen this chip holds
; and two of them are the eight a logic operation works in. Nothing is padded
; beyond that: the old fixed sixteen-character hex field sign-extended a
; sixteen-bit value into a sixty-four-bit one, so "1+1" came back as twelve
; leading zeros and 0002 - twelve bits of a number the chip never had. And
; printing 0000000000001000 for "12 AND 10" claims eight bits the operation
; refused to accept in the first place.
;
; F_LOGRES is what tells the two apart; see SEND_ANSWER.

; Half-seconds the Group A / Calculator banner is held after a RESET.
;
; The display board runs its own four-second banner when IT is reset, but it
; cannot see the keypad board's RESET button - so resetting the keypad board
; alone used to jump straight to the password with no banner at all, which is
; not what start-up looks like. This board now puts the banner up itself and
; holds it, so a reset looks the same whichever button you press.
;
; 6 = about three seconds. Lower it if you are testing resets repeatedly.
SPLASH_HOLD    EQU 6

; Bit flags (byte 20H is bit addressable) -------------------------------------
F_NEG          BIT 000H           ; current result is negative
F_ANS          BIT 001H           ; an answer exists
F_ANSNEG       BIT 002H           ; the stored answer is negative
F_SEED         BIT 003H           ; operand 1 was seeded from Ans
F_TMP          BIT 004H           ; scratch bit (division)
F_PRANK        BIT 005H           ; the prank is armed (C 7)
F_SHOW         BIT 006H           ; an answer is on the display board's screen
F_EQOUT        BIT 007H           ; TX_DEC16 is writing to the equation line
; Byte 21H is the second bit-addressable flag byte. It holds one flag, and it
; had to be a second byte because 20H was already full.
F_HOLD         BIT 008H           ; the display board is locked or asleep
F_CNTANS       BIT 009H           ; SER_PUT is counting the answer into ANSLEN
F_PWON         BIT 00AH           ; the password lock is switched on (C 8)
F_SLEEP        BIT 00BH           ; the home screen is up; the next key only wakes
F_ROWS1        BIT 00CH           ; C 9 and C A: answers on ONE row. Clear = two
                                  ; rows, which is what the calculator starts in,
                                  ; and what C 0 puts it back to
F_LOGRES       BIT 00DH           ; the answer came out of an 8-BIT logic
                                  ; operation, so the hex and binary forms of it
                                  ; are two and eight digits, not four and
                                  ; sixteen. Set by EVALUATE, read by SEND_ANSWER

; Internal RAM ----------------------------------------------------------------
;   00H..07H  register bank 0        08H..1FH  stack
;   20H       bit flags              21H..3CH  variables
; Only register bank 0 is used, so the stack cannot collide with banks 1..3.
STACK_TOP      EQU 007H
FLAGS2         EQU 021H           ; second flag byte - see F_HOLD above
PW_BUF         EQU 044H           ; the four digits being entered, 44H..47H
PW_CNT         EQU 048H           ; how many are in
PW_TRY         EQU 049H           ; wrong attempts so far
IDLE_LO        EQU 04AH           ; timer-0 overflows since the last key press
IDLE_HI        EQU 04BH
PW_SCRN        EQU 04CH           ; which lock screen is up, so the repaint in
                                  ; PWE_GETKEY puts back the right one:
                                  ; 0 = the password field, 1 = WRONG PASSWORD

; THE C 8 SETTING HAS TO SURVIVE THE RESET BUTTON.
;
; Internal RAM keeps its contents through a reset for as long as VCC stays up -
; only a real power cut scrambles it. So the setting is stored twice: the value
; and its ones complement. If the two still agree at start-up this was a warm
; reset and the setting is genuine; if they do not, the board was just powered
; on and RAM is rubbish, so the lock is armed by default.
;
; The tags are deliberately not 0 and 1. Uninitialised RAM is often full of 00H
; or 0FFH, and either of those must read as "no valid setting stored".
PW_ON_TAG      EQU 0A5H
PW_OFF_TAG     EQU 05AH
PW_STATE       EQU 04DH
PW_MIRROR      EQU 04EH
ANSLEN         EQU 022H           ; characters in the answer just sent. It is
                                  ; how * and D know whether there is anything
                                  ; to scroll - see the F_SHOW block in MAIN_LOOP
OP1_LO         EQU 042H           ; first operand, 16-bit. Moved up out of 21H,
OP1_HI         EQU 043H           ; which is now the second flag byte
CURVAL         EQU 023H           ; operand being typed
CURVAL_HI      EQU 024H
DIGCNT         EQU 025H           ; digits typed into CURVAL
OPCODE         EQU 026H           ; pending binary or prefix operation
OPSYMLEN       EQU 027H           ; characters the operator printed (for CLR)
SAVE_CUR       EQU 028H           ; operand 1, kept for CLR undo
SAVE_CUR_HI    EQU 029H
SAVE_DIG       EQU 02AH
NUM_LO         EQU 02BH           ; 16-bit working accumulator
NUM_HI         EQU 02CH
DIVISOR        EQU 02DH
DIVISOR_HI     EQU 02EH
REMAIN         EQU 02FH
REMAIN_HI      EQU 030H
TMPL           EQU 031H
TMPH           EQU 032H
TMPA           EQU 033H
TMPB           EQU 034H
TMPC           EQU 035H
ANS_LO         EQU 036H           ; the last answer
ANS_HI         EQU 037H
EQ_LEN         EQU 038H           ; characters sent on the equation line
CNT1           EQU 039H
CNT2           EQU 03AH
KEYTMP         EQU 03BH
FMT_MODE       EQU 041H           ; bit 0 = hex, bit 1 = binary, bit 2 = decimal
DIG_ANS        EQU 0FFH           ; DIGCNT value meaning "recalled from Ans"
DIGBUF         EQU 03CH           ; 5 bytes: 3CH..40H, decimal conversion scratch
;   21H       second flag byte     42H..43H  operand 1
; Everything used here is inside the lower 128 bytes, 00H..7FH, so the program
; does not depend on the AT89S52's extra upper RAM.

; Timing ----------------------------------------------------------------------
; MS_LOOPS 1 for a fast simulation; 20 for the real 11.0592 MHz board. Keep this
; the same on both boards.
MS_LOOPS       EQU 20
US50_LOOPS     EQU 23
DEBOUNCE       EQU 20             ; milliseconds, on the way down and up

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
                MOV KEY_BUS,#0FFH          ; a pin only reads back once a 1 has
                                           ; been written to it - the Ch3a rule
                MOV P0,#000H               ; diagnostic LEDs, if any are fitted
                LCALL SER_INIT
                MOV FLAGS2,#0              ; F_HOLD clear: assume the display is
                                           ; running until it says otherwise.
                                           ; F_ROWS1 clear too - answers start in
                                           ; the two-row layout, as the display
                                           ; board also does, so neither has to
                                           ; be told at power-up
                MOV ANS_LO,#0
                MOV ANS_HI,#0
                CLR F_ANS
                CLR F_ANSNEG
                CLR F_PRANK
                CLR F_SHOW
                MOV FMT_MODE,#004H         ; bit 2 only: decimal, as the manual says

                LCALL PW_RESTORE           ; the C 8 setting, if this was a
                                           ; RESET rather than a power-up

; The display board runs its own start-up screens for a moment. Wait before
; sending anything, or the first 002H is thrown away while it is still busy and
; the screen looks dead.
                MOV R5,#250
                LCALL DELAY_MS
                MOV R5,#250
                LCALL DELAY_MS

; HOLD ANY KEY DOWN WHILE PRESSING RESET AND THE BOARD STARTS IN KEY TEST.
; It never returns; press RESET again with nothing held to use the calculator.
                LCALL SCAN_ONCE
                JNC MAIN_BANNER            ; JC cannot reach KEY_TEST - it lives
                LJMP KEY_TEST              ; with the rest of the keypad code

; THE BANNER, ON EVERY RESET AND NOT ONLY ON THE DISPLAY BOARD'S OWN.
;
; 00CH is that board's "clear everything and show the home screen" byte, so this
; puts up
;
;       Group A
;       Calculator
;
; and holds it for SPLASH_HOLD half-seconds before anything else is sent. Then
; the password screen if the lock is on, or a clean calculator line if it is
; not. Start-up now looks the same whichever RESET button was pressed - and,
; because this board drives it rather than waiting to be driven, the screen
; always moves on afterwards instead of sitting on whatever was there.
MAIN_BANNER:    MOV A,#TX_CLEAR
                LCALL SER_PUT
                MOV R4,#SPLASH_HOLD
MB_WAIT:        MOV R5,#250
                LCALL DELAY_MS
                MOV R5,#250
                LCALL DELAY_MS
                DJNZ R4,MB_WAIT

; THE PASSWORD IS ASKED FOR HERE, ON THE BOARD THAT OWNS THE KEYPAD.
;
; It used to live on the display board, and that was the mistake. That board has
; the screen but not the keys, so it could only be told about the digits after
; this board had already counted them as a number - and the only way to stop it
; counting them was a second wire carrying BK_HOLD. When that wire is not fitted,
; or its byte is lost in the power-up race, the four password digits stayed in
; CURVAL and the session's first sum came out as 12341+1= 12342.
;
; The one-board program never had this fault, and the reason is structural, not
; clever: its keypad and its password are the same program, so nothing has to be
; announced across a wire at all. Splitting the calculator over two chips does
; not change which chip has to own the password - it is the one holding the keys.
;
; So PW_ENTRY runs here, reads the keypad directly, and the digits never reach
; CURVAL in the first place. Nothing has to arrive from the display board for it
; to be right, which is what makes it work on one wire.
MAIN_PW:        JNB F_PWON,NEW_LINE
                LCALL PW_ENTRY

NEW_LINE:       CLR F_SLEEP                ; the screen belongs to the calculator
                MOV IDLE_LO,#0             ; and the quiet time starts now
                MOV IDLE_HI,#0
                CLR TF0
                LCALL RESET_STATE
                LCALL TX_NEWLINE

MAIN_LOOP:      LCALL GET_KEY
                MOV KEYTMP,A

; WHAT THE KEYS DO WHILE AN ANSWER IS ON SCREEN.
;
; C always opens the display menu and leaves the answer where it is.
;
; A, B and D CHAIN FROM THE ANSWER, the way a real calculator does: "12+34= 46",
; then D or an operator, and the new line starts "Ans...".
;
; * and D used to scroll the answer whenever one was on screen, which is why D
; looked as though it had no Ans function at all. They now do that ONLY when
; there is genuinely something to scroll - when the answer text came to more
; than the 16 columns of the screen, which SEND_ANSWER measured into ANSLEN.
; With an ordinary answer, and with every error message, they are CLR and Ans.
;
; Anything else means the user has moved on, so the line is cleared first and
; the key is then handled normally.
                JNB F_SHOW,ML_LIVE
                CJNE A,#'C',ML_S_SCR
                LCALL MENU_DISPLAY         ; the answer stays on screen
                SJMP MAIN_LOOP
ML_S_SCR:       PUSH ACC
                MOV A,ANSLEN
                CLR C
                SUBB A,#17                 ; 17 or more will not fit on one row
                POP ACC
                JC ML_S_ANS                ; it fits: * and D keep their jobs
                CJNE A,#'*',ML_S_D
                MOV A,#TX_SCRL
                LCALL SER_PUT
                SJMP MAIN_LOOP
ML_S_D:         CJNE A,#'D',ML_S_ANS
                MOV A,#TX_SCRR
                LCALL SER_PUT
                SJMP MAIN_LOOP

; A, B and D all continue from the answer. D is handled by DO_ANS, which starts
; the new line itself; A and B need the line seeded before the menu opens, or
; the operator would land on an empty line and be read as a leading sign.
ML_S_ANS:       CLR F_SHOW                 ; a real key: the answer is finished
                CJNE A,#'D',ML_S_A
; Not LJMP DO_ANS. That routine looks at OPCODE and DIGCNT first, and after a
; result those still hold the sum that has just been worked out - so it saw a
; second operand already in place and answered ERR SYNTAX. The line has to be
; started fresh before Ans goes on it, which is exactly what SEED_ANS does.
; SEED_ANS cannot report a full line here: it has just cleared it.
                LCALL SEED_ANS
                SJMP MAIN_LOOP
ML_S_A:         CJNE A,#'A',ML_S_B
                LCALL SEED_ANS
                LCALL MENU_ARITH
                SJMP MAIN_LOOP
ML_S_B:         CJNE A,#'B',ML_S_NEW
                LCALL SEED_ANS
                LCALL MENU_LOGIC
                SJMP MAIN_LOOP
ML_S_NEW:       LCALL RESET_STATE          ; a digit, CLR or =: start fresh
                LCALL TX_NEWLINE
                MOV A,KEYTMP

ML_LIVE:        CJNE A,#'A',ML_B
                LCALL MENU_ARITH
                SJMP MAIN_LOOP
ML_B:           CJNE A,#'B',ML_C
                LCALL MENU_LOGIC
                SJMP MAIN_LOOP
ML_C:           CJNE A,#'C',ML_STAR
                LCALL MENU_DISPLAY
                SJMP MAIN_LOOP
ML_STAR:        CJNE A,#'*',ML_HASH
                LCALL DO_CLEAR
                SJMP MAIN_LOOP
ML_HASH:        CJNE A,#'#',ML_D
                LJMP DO_EQUALS
ML_D:           CJNE A,#'D',ML_DIGIT
                LJMP DO_ANS

; Only 0..9 may reach this point.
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
ML_ECHO:        MOV A,KEYTMP               ; send the key that was pressed
                LCALL EQ_SEND
                LJMP MAIN_LOOP
ML_OVER:        MOV DPTR,#ERR_RANGE
                LJMP ERR_EXIT
ML_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT
ML_BADKEY:      MOV DPTR,#ERR_KEY
                LJMP ERR_EXIT

; Common exits. Both reset the stack, because they are reached from inside
; nested calls (menu handlers, EVALUATE, ...) that never return.
RESULT_EXIT:    MOV SP,#STACK_TOP
                MOV ANS_LO,NUM_LO
                MOV ANS_HI,NUM_HI
                SETB F_ANS
                CLR F_ANSNEG
                JNB F_NEG,RX_SEND
                SETB F_ANSNEG
RX_SEND:        LCALL CHECK_PRANK          ; armed: the joke goes instead
                JC RX_SHOWN
                LCALL SEND_ANSWER
RX_SHOWN:       SETB F_SHOW
                LJMP MAIN_LOOP

ERR_EXIT:       MOV SP,#STACK_TOP          ; DPTR = the error message
                MOV A,#TX_RESULT
                LCALL SER_PUT
                MOV ANSLEN,#0              ; every message fits the screen, so
                CLR F_CNTANS               ; * and D stay CLR and Ans here
                LCALL TX_STR
                MOV A,#TX_END
                LCALL SER_PUT
                SETB F_SHOW
                LJMP MAIN_LOOP

; Clear the working state. ANS and the flags above it are kept.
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
; SENDING
;===============================================================================
SER_INIT:       MOV TMOD,#SER_TMOD
                MOV TH1,#SER_RELOAD
                MOV TL1,#SER_RELOAD
                SETB TR1                   ; timer 1 free-runs from here on
                MOV SCON,#SER_SCON
                CLR TI
                MOV TH0,#0                 ; timer 0 too, for the idle timing
                MOV TL0,#0
                CLR TF0
                SETB TR0
                RET

; Send the character in A and wait for the stop bit to finish. A is preserved.
;
; Waiting is deliberate. The display board cannot say "stop", so the only thing
; keeping the two in step is that this one refuses to start a second character
; before the first has left.
SER_PUT:        MOV SBUF,A
SP_WAIT:        JNB TI,SP_WAIT
                CLR TI
; While an answer is going across, count it. The keypad board is the only one
; that knows how long the answer text turned out to be, and * and D need to know
; whether it is longer than the 16-column screen before they decide whether they
; are scroll keys or CLR and Ans.
                JNB F_CNTANS,SP_END
                INC ANSLEN
SP_END:         RET

; Tell the display board to start a fresh equation.
TX_NEWLINE:     MOV A,#TX_START
                LCALL SER_PUT
                CLR F_SHOW
                RET

; Send the character in A as part of the equation, and count it so that CLR
; knows how much to take back and ML_DOK can refuse a twenty-first character.
EQ_SEND:        LCALL SER_PUT
                INC EQ_LEN
                RET

; Send the zero-terminated code string at DPTR. DPTR is left past the 0.
TX_STR:         CLR A
                MOVC A,@A+DPTR
                JZ TXS_END
                LCALL SER_PUT
                INC DPTR
                SJMP TX_STR
TXS_END:        RET

; Send the zero-terminated string at DPTR as part of the equation, counting the
; characters and recording how many, so CLR can remove the whole symbol.
;
; TX_LIT is an escape, not a character: it is sent on but not counted, so that
; the square-root and superscript-two symbols still cost ONE column on line 1
; and ONE backspace when CLR takes them away again.
EQ_SEND_STR:    MOV OPSYMLEN,#0
EQS_LOOP:       CLR A
                MOVC A,@A+DPTR
                JZ EQS_END
                MOV A,EQ_LEN
                CJNE A,#EQ_MAX,EQS_ROOM
                SETB C                     ; the line is full
                RET
EQS_ROOM:       CLR A
                MOVC A,@A+DPTR
                CJNE A,#TX_LIT,EQS_PUT
                LCALL SER_PUT              ; the escape itself is not a column
                INC DPTR
                CLR A
                MOVC A,@A+DPTR
EQS_PUT:        LCALL EQ_SEND
                INC OPSYMLEN
                INC DPTR
                SJMP EQS_LOOP
EQS_END:        CLR C
                RET

; Send "Ans" as three equation characters.
EQ_PUT_ANS:     MOV A,EQ_LEN
                CLR C
                SUBB A,#EQ_MAX
                JNC EPA_FULL
                MOV DPTR,#SYM_ANS
                LCALL EQ_SEND_STR
                RET
EPA_FULL:       SETB C
                RET

; Put the '=' on the end of the line.
;
; EVERY finished calculation ends with one, so the screen always reads the way a
; calculator is written: "12+34= 46", "12^2= 144". The two-number functions get
; theirs from DO_EQUALS when '#' is pressed. The one-number functions - square,
; square root, power of ten and NOT - answer on the spot without waiting for
; '#', so they have to put it there themselves; without this they showed
; "12^2 144", which reads like two separate things rather than a sum.
;
; It also puts the display board into its "waiting for the answer" state, so the
; orange LED and "Computing..." behave the same way for every function.
EQ_PUT_EQUALS:  MOV A,#'='
                LJMP EQ_SEND

; Send the finished answer: 003H, the number, 00DH. FMT_MODE picks the base -
; exactly one of them, since C 3 / C 4 / C 5 became exclusive.
;
; DECIMAL IS A SIGNED NUMBER. HEXADECIMAL AND BINARY ARE A BIT PATTERN.
;
; Decimal is how people write numbers, so a negative one is written the way
; people write it: a minus sign in front of the size. "-1".
;
; Hexadecimal and binary are not another way of writing a number - they are how
; the machine HOLDS it, and a sixteen-bit machine holds a negative value as its
; TWO'S COMPLEMENT. -1 is not "minus one written in hex"; it is the sixteen bits
; that are all ones. No sign is printed at all, which is what every calculator
; with a BASE-N or programmer mode does.
;
; THE WIDTH FOLLOWS THE OPERATION. An arithmetic answer is the whole sixteen-bit
; word - four hex digits or sixteen binary ones - and a logic answer is the
; eight bits it was allowed to use, so two hex digits or eight binary ones.
; That is the assignment brief read straight off the page: 16-bit arithmetic,
; 8-bit logic. Leading zeros are part of the pattern rather than clutter, and
; the width never changes within a group, so the bits line up under each other
; from one answer to the next.
;
;       1+1       (BIN) 0000000000000010     (HEX) 0002
;       12 AND 10 (BIN) 00001000             (HEX) 08
;
; NO 'h' OR 'b' IN FRONT OF THE ANSWER. The base is named on the end of LINE 1
; instead, so line 2 carries the pattern and nothing else. Line 1 keeps the sum
; the user typed in every base - there is nothing to gain by taking it away, and
; "1+1= (BIN)" over the pattern reads as one sentence.
SEND_ANSWER:    MOV A,FMT_MODE
                JB ACC.2,SA_SEND           ; decimal: line 1 keeps the equation

; Line 1 for hex and binary: THE SUM EXACTLY AS IT WAS TYPED, with the base
; named on the end of it.
;
;       1+1= (BIN)                  1+1= (HEX)
;       0000000000000010            0002
;
; It used to throw the typed expression away and rebuild line 1 as the DECIMAL
; value of the answer - "2 = (BIN)" - so the one thing the user wanted to see
; converted, their own sum, was the one thing that disappeared off the screen.
; Appending is also the safer of the two: nothing is re-sent, so line 1 cannot
; end up out of step with what was actually keyed.
;
; The longest this can be is "65535x65535=" plus " (BIN)", eighteen characters,
; inside the twenty EQ_MAX allows.
                MOV DPTR,#TXT_INBIN
                MOV A,FMT_MODE
                JNB ACC.0,SA_L1STR
                MOV DPTR,#TXT_INHEX
SA_L1STR:       LCALL EQ_STR

SA_SEND:        MOV A,#TX_RESULT
                LCALL SER_PUT
                MOV ANSLEN,#0              ; count what follows, so * and D can
                SETB F_CNTANS              ; tell a scrollable answer from a
                                           ; short one - see MAIN_LOOP
                MOV A,FMT_MODE
                JNB ACC.2,SA_PATTERN       ; not decimal: show the bit pattern

; Decimal: a sign, then the magnitude.
                JNB F_NEG,SA_DEC
                MOV A,#'-'
                LCALL SER_PUT
SA_DEC:         MOV NUM_LO,ANS_LO
                MOV NUM_HI,ANS_HI
                LCALL TX_DEC16
                SJMP SA_END

; Hex and binary: the sixteen bits themselves, two's complement when negative.
SA_PATTERN:     MOV NUM_LO,ANS_LO
                MOV NUM_HI,ANS_HI
                JNB F_NEG,SA_BASE
                CLR C                      ; NUM = 0 - ANS, sixteen bits wide
                CLR A
                SUBB A,ANS_LO
                MOV NUM_LO,A
                CLR A
                SUBB A,ANS_HI
                MOV NUM_HI,A
SA_BASE:        MOV A,FMT_MODE
                JNB ACC.0,SA_BIN
; HEX. FOUR digits for an arithmetic answer - one hex digit is four bits, so
; four of them are the sixteen the chip holds and the brief's "results up to
; 16-bits" is exactly what comes out. TWO digits for a logic answer, because
; AND / OR / XOR / NAND / NOR / XNOR / NOT are 8-bit operations and eight bits
; are two hex digits. High byte first, so the pattern reads the way it is held.
                JB F_LOGRES,SA_HLOW        ; 8-bit result: the low byte only
                MOV A,NUM_HI
                LCALL TX_HEXB
SA_HLOW:        MOV A,NUM_LO
                LCALL TX_HEXB
                SJMP SA_END
; BINARY, on the same rule: SIXTEEN digits for arithmetic, EIGHT for logic.
; Leading zeros are part of the pattern rather than clutter - the width never
; changes within a group, so the bits line up under each other from one answer
; to the next.
SA_BIN:         JB F_LOGRES,SA_BLOW
                MOV A,NUM_HI
                LCALL TX_BINB
SA_BLOW:        MOV A,NUM_LO
                LCALL TX_BINB
SA_END:         CLR F_CNTANS
                MOV A,#TX_END
                LCALL SER_PUT
                RET

; Send the zero-terminated string at DPTR onto the EQUATION line, counting the
; characters the way EQ_SEND does. TX_STR sends the same bytes but does not
; count them, and line 1 has to know how long it is.
EQ_STR:         CLR A
                MOVC A,@A+DPTR
                JZ EQSTR_END
                LCALL EQ_SEND
                INC DPTR
                SJMP EQ_STR
EQSTR_END:      RET

; Send NUM_HI:NUM_LO in decimal. The digits come out least significant first,
; so they are collected in DIGBUF and read back in reverse. NUM is destroyed.
TX_DEC16:       MOV R0,#DIGBUF
                MOV CNT2,#0
TD_LOOP:        MOV DIVISOR,#10
                MOV DIVISOR_HI,#0
                LCALL DIV16
                MOV A,REMAIN
                ADD A,#'0'
                MOV @R0,A
                INC R0
                INC CNT2
                MOV A,NUM_LO
                ORL A,NUM_HI
                JNZ TD_LOOP
                MOV TMPA,CNT2
TD_OUT:         MOV A,TMPA
                DEC A
                MOV TMPA,A
                ADD A,#DIGBUF
                MOV R0,A
                MOV A,@R0
                LCALL DEC_OUT
                DJNZ CNT2,TD_OUT
                RET

; One decimal digit, either straight down the wire or onto the equation line.
DEC_OUT:        JB F_EQOUT,DO_EQ
                LJMP SER_PUT
DO_EQ:          LJMP EQ_SEND

; Redraw line 1 as "<prefix><operand>". A prefix function has to appear IN FRONT
; of a number whose digits have already gone across, and the link runs one way,
; so the only way to put it there is to start the line again and re-send it.
; DPTR = the prefix, OP1 = the operand that was saved before the sum ran.
;
; The manual draws these with the CGRAM square-root and superscript-two
; characters. Those live at 08H..0FH, which collide with the protocol's own
; control bytes, so each one travels behind the TX_LIT escape instead.
REWRITE_UNARY:  PUSH DPH
                PUSH DPL
                LCALL TX_NEWLINE
                POP DPL
                POP DPH
                LCALL EQ_SEND_STR
; NUM currently holds the ANSWER, and RESULT_EXIT reads it from there straight
; after this returns - but TX_DEC16 destroys NUM as it divides out the digits.
; So the answer is parked while the operand is printed, and put back afterwards.
                MOV SAVE_CUR,NUM_LO
                MOV SAVE_CUR_HI,NUM_HI
                MOV NUM_LO,OP1_LO
                MOV NUM_HI,OP1_HI
                SETB F_EQOUT
                LCALL TX_DEC16             ; this destroys NUM
                CLR F_EQOUT
                MOV NUM_LO,SAVE_CUR
                MOV NUM_HI,SAVE_CUR_HI
                RET

; Send the byte in A as two hexadecimal digits.
TX_HEXB:        MOV TMPC,A
                SWAP A
                ANL A,#00FH
                LCALL TX_NIB
                MOV A,TMPC
                ANL A,#00FH
                LCALL TX_NIB
                RET
TX_NIB:         MOV DPTR,#HEXTAB
                MOVC A,@A+DPTR
                LJMP SER_PUT

; Send the byte in A as eight binary digits, most significant first.
TX_BINB:        MOV R2,#8
TB_LOOP:        RLC A
                MOV R3,A
                MOV A,#'0'
                JNC TB_PUT
                MOV A,#'1'
TB_PUT:         LCALL SER_PUT
                MOV A,R3
                DJNZ R2,TB_LOOP
                RET

;===============================================================================
; MENUS
;-------------------------------------------------------------------------------
; A menu is sent as three parts - 004H, the title, 00BH, the option list, 006H.
; The display board puts the title on line 1 and scrolls the list through the
; sixteen-character window on line 2, which is the layout the user manual draws
; for all three menus:
;
;       A: Math   *< D>          B: Logic  *< D>          C: Menu   *< D>
;       1. +   2. -   3.         1. AND   2. OR           Scroll: 1. Manu
;
; While the menu is open * and D are passed straight through as scroll commands,
; so every option can be read; in AUTO mode the display board walks the list
; along by itself and you can still press your number at any time. Closing the
; menu sends 012H, which puts the equation back on line 1 untouched.
;
; Each menu table below is TWO zero-terminated strings, the title then the list,
; so one DPTR carries both: TX_STR stops on the 0 between them.
;===============================================================================
; Show the menu at DPTR and wait for a choice.
; Exit: A = the key pressed, never * or D.
MENU_SHOW:      MOV A,#TX_MENU1
                LCALL SER_PUT
                LCALL TX_STR               ; the title
                MOV A,#TX_MSEP
                LCALL SER_PUT
                INC DPTR                   ; step over the 0 between the two
                LCALL TX_STR               ; the option list
                MOV A,#TX_NOTE2
                LCALL SER_PUT
MS_KEY:         LCALL GET_KEY
                CJNE A,#'*',MS_K_D
                MOV A,#TX_SCRL
                LCALL SER_PUT
                SJMP MS_KEY
MS_K_D:         CJNE A,#'D',MS_DONE
                MOV A,#TX_SCRR
                LCALL SER_PUT
                SJMP MS_KEY
; The choice is parked in KEYTMP while the close byte goes out - the main loop
; has finished with KEYTMP by the time any menu runs, so it is free here.
MS_DONE:        MOV KEYTMP,A
                MOV A,#TX_MCLOSE
                LCALL SER_PUT
                MOV A,KEYTMP
                RET


;===============================================================================
; THE C MENU - display options
;-------------------------------------------------------------------------------
; This menu lives here rather than on the display board for one reason: options
; 3, 4 and 5 switch the number bases, and the bases change how the ANSWER TEXT
; is built. This board builds it, so this board has to own them. The link runs
; one way, so the display board could never tell this one that a base had been
; switched.
;
; The other seven options are purely about the display, so each sends a single
; byte and the display board acts on it. The user cannot tell the difference -
; the keys and the order are exactly as the user manual lists them.
;===============================================================================
MENU_DISPLAY:   MOV DPTR,#CMENU_TEXT
                LCALL MENU_SHOW

                CJNE A,#'1',MC_2
                MOV A,#TX_MANUAL
                LCALL SER_PUT
                MOV DPTR,#MSG_SCR1
                LJMP MC_NOTE
MC_2:           CJNE A,#'2',MC_3
                MOV A,#TX_AUTO
                LCALL SER_PUT
                MOV DPTR,#MSG_SCR2
                LJMP MC_NOTE

; 3, 4 and 5 pick THE base the answer is shown in, and they are exclusive - one
; is on and the other two are off, the way the DEC / HEX / BIN key of a real
; calculator works.
;
; They used to be three independent switches, so whichever were on were all
; printed and a single answer went across as "46 h2E b101110" - three forms of
; the same number, long enough to need scrolling to read. Asking for binary and
; being given decimal as well is not what "3. Bin" says it does. Setting
; FMT_MODE outright instead of toggling one bit also retires the "Keep 1 base
; ON" guard: the answer line can no longer end up empty, because exactly one
; bit is always set.
MC_3:           CJNE A,#'3',MC_4
                MOV FMT_MODE,#002H         ; bit 1 only = binary
                MOV DPTR,#MSG_BINON
                LJMP MC_NOTE
MC_4:           CJNE A,#'4',MC_5
                MOV FMT_MODE,#004H         ; bit 2 only = decimal
                MOV DPTR,#MSG_DECON
                LJMP MC_NOTE
MC_5:           CJNE A,#'5',MC_6
                MOV FMT_MODE,#001H         ; bit 0 only = hexadecimal
                MOV DPTR,#MSG_HEXON
                LJMP MC_NOTE

; 6 - lock now. The lock screen runs HERE, for the same reason it runs here at
; power-up: the board with the keypad is the only one that can keep the password
; digits out of the sum. Locking also clears your working, which the manual has
; always said, so the line is dropped either way.
MC_6:           CJNE A,#'6',MC_7
                JNB F_PWON,MC_6_OFF        ; no password set, nothing to lock with
                LCALL RESET_STATE
                CLR F_SHOW
                LCALL PW_ENTRY
                LCALL TX_NEWLINE
                RET
MC_6_OFF:       MOV DPTR,#MSG_PWDIS
                LJMP MC_NOTE

; 7 - arm or disarm the prank. It stays on until pressed again, so you can set
; it and walk away. See CHECK_PRANK.
MC_7:           CJNE A,#'7',MC_8
                CPL F_PRANK
                MOV DPTR,#MSG_PRANKOFF
                JNB F_PRANK,MC_NOTE
                MOV DPTR,#MSG_PRANKON
                LJMP MC_NOTE

; 8 - password on or off. The setting lives here now, with the lock screen it
; controls.
MC_8:           CJNE A,#'8',MC_9
                CPL F_PWON
                LCALL PW_SAVE              ; so the RESET button remembers it
                MOV DPTR,#MSG_PWOFF
                JNB F_PWON,MC_NOTE
                MOV DPTR,#MSG_PWONMSG
                LJMP MC_NOTE
; 9 and 0 - ONE-LINE AND TWO-LINE MODE. The display board owns the function set
; and the layout, so a single byte is all that goes across; but the mode is the
; same setting C A carries, so F_ROWS1 is kept in step here as well. Without
; that, C 9 followed by C A turned one-line mode ON a second time instead of
; off, because the toggle was working from a stale copy of a flag the display
; board had already changed.
;
; NO CONFIRMATION NOTE IS SENT, and that is on purpose: a note is printed on
; line 2, and line 2 is exactly the row C 9 has just switched off. The display
; board answers with the string screen instead, which is both the Topic 2 basic
; function and the confirmation.
;
; Neither one waits for anything. They used to leave the display board holding
; this keypad in WAIT_ANY until a key came back to dismiss the screen, which is
; what made C 9 and C 0 feel like the board had locked up.
MC_9:           CJNE A,#'9',MC_0
                SETB F_ROWS1
                MOV A,#TX_LINE1
                LJMP SER_PUT
MC_0:           CJNE A,#'0',MC_A
                CLR F_ROWS1
                MOV A,#TX_LINE2
                LJMP SER_PUT

; A - how a finished sum is laid out. TWO ROWS IS THE DEFAULT, because that is
; the layout that always works: the equation stays on line 1 and the answer has
; the whole of line 2 to itself, so nothing is ever pushed off the screen.
;
; The one-row form is the old behaviour - "12+34= 46" on a single line, falling
; back to two rows only when the two together do not fit - and it is now
; something you ask for here rather than what you get by default.
;
; The setting lives on the display board, which is where the layout decision is
; taken, so a byte goes across for it. It is a lettered option and not a
; numbered one because 1 to 0 were already spoken for; * and D are not offered,
; because MENU_SHOW keeps those two for scrolling the list.
MC_A:           CJNE A,#'A',MC_EXIT
                CPL F_ROWS1
                MOV DPTR,#MSG_ROWS2
                MOV A,#TX_ROWS2
                JNB F_ROWS1,MC_A_GO
                MOV DPTR,#MSG_ROWS1
                MOV A,#TX_ROWS1
MC_A_GO:        LCALL SER_PUT              ; SER_PUT leaves DPTR alone, so the
                LJMP MC_NOTE               ; message is still there for MC_NOTE
MC_EXIT:        RET                        ; C, or anything not listed, closes it

; Confirm the choice on line 2 of the display board.
MC_NOTE:        MOV A,#TX_NOTE1
                LCALL SER_PUT
                LCALL TX_STR
                MOV A,#TX_NOTE2
                LCALL SER_PUT
                RET

; Flip one bit of FMT_MODE. A holds the bit to flip. The request is refused
; (carry set) when it would switch off the last remaining base, because the
; answer line would then be empty.
FMT_TOGGLE:     XRL A,FMT_MODE
                JNZ FT_OK
                SETB C                     ; the result would be "show nothing"
                RET
FT_OK:          MOV FMT_MODE,A
                CLR C
                RET

; THE PRANK. While it is armed, every completed calculation sends the joke
; screen instead of the answer. It does not matter which sum - only that there
; was something to work out, which is why a bare "1 =" does not trigger it: that
; line carries neither an operator nor a recalled Ans.
;
; Carry = 1 means the joke was sent and there is no answer to send.
CHECK_PRANK:    JNB F_PRANK,CP_NO
                MOV A,OPCODE               ; an A- or B-menu operation, or
                JNZ CP_GO
                JNB F_SEED,CP_NO           ; a recalled Ans standing on its own
CP_GO:          MOV A,#TX_JOKE
                LCALL SER_PUT
                SETB C
                RET
CP_NO:          CLR C
                RET

; 'A' - arithmetic menu. Binary choices fall through to SET_BINARY, unary
; choices compute straight away.
MENU_ARITH:     MOV DPTR,#AMENU_TEXT
                LCALL MENU_SHOW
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
MA_CANCEL:      RET

; 'B' - logic menu. Every operation here is 8-bit.
MENU_LOGIC:     MOV DPTR,#BMENU_TEXT
                LCALL MENU_SHOW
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
MB_CANCEL:      RET

; Carry = 1 when the opcode in A is one of the six logic operations,
; OP_AND..OP_XNOR. Destroys A; leaves R7, DPTR and every other register alone.
;
; Arithmetic works on the full 16-bit range, logic does not, so the two groups
; have to be told apart at each point where an operand becomes final.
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
; Entry: R7 = operation code, DPTR = zero-terminated symbol to send.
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
                LCALL EQ_SEND_STR          ; sends the symbol, sets OPSYMLEN
                JC SB_FULL
                RET
; An operator pressed on an empty line. + and - are read as a sign, so you can
; still type -12. Everything else chains from the last answer, which is what a
; scientific calculator does when it turns a leading "x" into "Ans x". Ans is 0
; until the first result, so "x 9 =" gives 0 on a fresh calculator - again the
; same as the real thing.
;
; The symbol is swapped as well as the opcode. SYM_ADD and SYM_SUB are spaced
; for use between two operands (" + "), which is wrong for a sign - it would
; send "- 12" - so a sign uses the bare character instead.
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
                LCALL EQ_PUT_ANS           ; send "Ans" in front of the operator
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
; DPTR = symbol to send. The next digits become the unary operand.
SET_PREFIX:     MOV OPCODE,R7
                MOV SAVE_CUR,#0
                MOV SAVE_CUR_HI,#0
                MOV SAVE_DIG,#0
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                MOV DIGCNT,#0
                LCALL EQ_SEND_STR
                JC SPF_FULL
                RET
SPF_FULL:       MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT

;===============================================================================
; KEY ACTIONS
;===============================================================================
; '*' - clear one character, or clear everything on an empty line.
DO_CLEAR:       MOV A,EQ_LEN
                JZ DC_ALL
                MOV A,DIGCNT
                JZ DC_OPER
                CJNE A,#DIG_ANS,DC_DIGIT
                MOV CNT1,#3                ; remove a recalled "Ans" in one press
                LCALL TX_BACKN
                MOV DIGCNT,#0
                MOV CURVAL,#0
                MOV CURVAL_HI,#0
                RET
DC_DIGIT:       MOV CNT1,#1                ; remove one typed digit
                LCALL TX_BACKN
                DEC DIGCNT
                MOV NUM_LO,CURVAL
                MOV NUM_HI,CURVAL_HI
                MOV DIVISOR,#10
                MOV DIVISOR_HI,#0
                LCALL DIV16
                MOV CURVAL,NUM_LO
                MOV CURVAL_HI,NUM_HI
                RET
DC_OPER:        MOV A,OPCODE
                JZ DC_SEED
                MOV CNT1,OPSYMLEN          ; remove the whole operator symbol
                LCALL TX_BACKN
                MOV OPCODE,#0
                MOV OPSYMLEN,#0
                MOV CURVAL,SAVE_CUR        ; give operand 1 back to the user
                MOV CURVAL_HI,SAVE_CUR_HI
                MOV DIGCNT,SAVE_DIG
                RET
DC_SEED:        MOV CNT1,#3                ; only "Ans" was on the line
                LCALL TX_BACKN
                LCALL RESET_STATE
                RET
; One press past the beginning of the line clears the whole calculator, and the
; manual says so on screen rather than leaving you guessing.
DC_ALL:         LCALL RESET_STATE
                LCALL TX_NEWLINE
                MOV DPTR,#MSG_CLEARED
                LCALL MC_NOTE
                RET

; Send CNT1 backspaces and take them off the count.
TX_BACKN:       MOV A,CNT1
                JZ TXB_END
TXB_LOOP:       MOV A,#TX_BACK
                LCALL SER_PUT
                MOV A,EQ_LEN
                JZ TXB_NEXT
                DEC EQ_LEN
TXB_NEXT:       DJNZ CNT1,TXB_LOOP
TXB_END:        RET

; '#' - evaluate the pending binary or prefix operation.
; '=' on a COMPLETELY empty line does nothing: there is nothing to work out, so
; a real calculator just sits there. The check happens before the '=' is sent,
; or a stray '=' would be left on the display board's line 1.
DO_EQUALS:      MOV A,OPCODE               ; an operator waiting?
                JNZ DEQ_GO
                JB F_SEED,DEQ_GO           ; or "Ans" on the line?
                MOV A,DIGCNT               ; or some digits typed?
                JNZ DEQ_GO
; Nothing on the line at all. A real calculator answers 0 - press = on a bare
; screen and it says 0 - and it used to do nothing whatsoever here, which makes
; a working key look like a dead one. EVALUATE with no operator returns CURVAL,
; and RESET_STATE has left that at 0, so falling through gives exactly "= 0".
; The '=' hugs the expression - "12x5=" - which is how the user manual draws
; every worked example. The space that separates it from the answer is added by
; the display board when it merges the two onto line 1.
DEQ_GO:         MOV A,#'='
                LCALL EQ_SEND
                LCALL EVALUATE
                LJMP RESULT_EXIT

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
                LJMP MAIN_LOOP

DA_FIRST:       LCALL SEED_ANS
                JC DA_FULL
                LJMP MAIN_LOOP

; Start a new line whose first operand is the last answer, and put "Ans" on it.
; Carry comes back from EQ_PUT_ANS: set means the line had no room. Used by the
; D key and by A and B pressed while an answer is showing, so that "12+34= 46"
; followed by an operator reads "Ans+..." instead of starting from nothing.
SEED_ANS:       LCALL RESET_STATE
                LCALL TX_NEWLINE
                MOV OP1_LO,ANS_LO
                MOV OP1_HI,ANS_HI
                SETB F_SEED
                LJMP EQ_PUT_ANS

; No answer stored yet. A real calculator still has an Ans - it is 0 until the
; first sum - so make it 0 and take the ordinary path. This used to clear the
; line and show nothing, so on a fresh start the D key looked broken.
DA_FRESH:       MOV ANS_LO,#0
                MOV ANS_HI,#0
                CLR F_ANSNEG
                SETB F_ANS
                LJMP DO_ANS                ; F_ANS is set now, so this cannot loop

DA_BAD:         MOV DPTR,#ERR_SYNTAX
                LJMP ERR_EXIT
DA_FULL:        MOV DPTR,#ERR_LINEFULL
                LJMP ERR_EXIT
DA_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT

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

; Leading + or - is a unary sign, applied when # is pressed.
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
DSIGN_DONE:     LJMP RESULT_EXIT
DSIGN_BAD:      MOV DPTR,#ERR_SYNTAX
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
DSQ_HAVE:       LCALL LOAD_UNARY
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
DSQ_SHOW:       MOV DPTR,#SYM_SQUARE       ; typed first, so the symbol follows
                LCALL EQ_SEND_STR
                LCALL EQ_PUT_EQUALS
                LJMP RESULT_EXIT
DSQ_OVF:        MOV DPTR,#ERR_OVF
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
DSR_HAVE:       LCALL LOAD_UNARY
                MOV OP1_LO,NUM_LO          ; SQRT16 destroys NUM
                MOV OP1_HI,NUM_HI
                LCALL SQRT16
                MOV NUM_LO,A
                MOV NUM_HI,#0
                CLR F_NEG
                MOV A,OPCODE
                CJNE A,#OP_SQRT,DSR_SHOW
                LJMP RESULT_EXIT
DSR_SHOW:       MOV DPTR,#SYM_SQRT         ; the manual puts it in FRONT: sqrt81
                LCALL REWRITE_UNARY
                LCALL EQ_PUT_EQUALS
                LJMP RESULT_EXIT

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
DTP_HAVE:       LCALL LOAD_UNARY
                MOV OP1_LO,NUM_LO          ; the exponent, for the redraw
                MOV OP1_HI,NUM_HI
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
DTP_SHOW:       MOV DPTR,#SYM_TENPOW       ; reads 10^3
                LCALL REWRITE_UNARY
                LCALL EQ_PUT_EQUALS
                LJMP RESULT_EXIT
DTP_OVF:        MOV DPTR,#ERR_OVF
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
                MOV OP1_LO,NUM_LO          ; the operand, for the redraw
                MOV OP1_HI,NUM_HI
                MOV A,NUM_HI
                JNZ DN_WIDE
                MOV A,NUM_LO
                CPL A
                MOV NUM_LO,A
                MOV NUM_HI,#0
                CLR F_NEG
                SETB F_LOGRES              ; a ones complement of ONE byte
                MOV A,OPCODE
                CJNE A,#OP_NOT,DN_SHOW
                LJMP RESULT_EXIT
DN_SHOW:        MOV DPTR,#SYM_NOT          ; reads "NOT 170"; see SYM_NOT
                LCALL REWRITE_UNARY
                LCALL EQ_PUT_EQUALS
                LJMP RESULT_EXIT
DN_WIDE:        MOV DPTR,#ERR_8BIT
                LJMP ERR_EXIT

;===============================================================================
; ARITHMETIC AND LOGIC ENGINE
;===============================================================================
; Evaluate  OP1 <operation> CURVAL  into NUM_HI:NUM_LO, sign in F_NEG.
; Every failure path jumps to ERR_EXIT, so a normal return means success.
EVALUATE:       CLR F_LOGRES               ; assume 16-bit until a logic
                                           ; operation says otherwise
                MOV A,OPCODE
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
; hands back what is on the display. So "1 =" answers 1 and "Ans =" answers the
; stored answer. (A completely empty line never gets here: DO_EQUALS ignores the
; key outright.)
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
; ANS_HI:ANS_LO - the sign lives in F_ANSNEG - so carrying on would quietly
; compute with the wrong number: Ans = -3 would behave as +3. Refusing is the
; honest answer, and the same principle as ERR 8-BIT ONLY: better a clear error
; than a confident wrong result.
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
                LCALL DIV16                ; NUM becomes the quotient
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

; x^y by repeated 16-bit multiplication, with an overflow check at every step.
; Zero and one are handled directly so a large exponent cannot create a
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
EV_POW_GENERAL: MOV OP1_LO,CURVAL          ; exponent countdown
                MOV OP1_HI,CURVAL_HI
                MOV CURVAL,NUM_LO          ; multiplier = the original base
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
                SETB F_LOGRES              ; 8-bit in, 8-bit out - and 8-bit on
                RET                        ; the screen when the base is changed

; CURVAL_HI:CURVAL = CURVAL_HI:CURVAL * 10 + the digit in A.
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
                MOV TMPB,A                 ; high byte before the digit carry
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
M16_OVF:        SETB C
                RET

; NUM = NUM - CURVAL. A borrow gives the magnitude and sets F_NEG.
SUB16:          MOV A,NUM_LO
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
                JNC DIV_SET                ; the remainder was big enough
                JB F_TMP,DIV_SET           ; seventeenth bit set: still big
                SJMP DIV_NEXT
DIV_SET:        MOV REMAIN,TMPL
                MOV REMAIN_HI,TMPH
                ORL NUM_LO,#001H
DIV_NEXT:       DJNZ R2,DIV_LOOP
                RET

; A = floor(sqrt(NUM)). Subtracts the odd numbers 1, 3, 5, ... in turn; the
; count of successful subtractions is the root. NUM is destroyed.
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
; KEYPAD
;===============================================================================
; Wait for one key and return its ASCII character in A.
;
; Two things happen here that did not before. The back wire is checked on every
; scan pass, so a lock or a power save on the display board is noticed within
; one pass of the keypad; and while that hold is in force the key is forwarded
; and NOT returned to the caller, so no menu, no operand and no equation on this
; board can be disturbed by the digits of a password.
GET_KEY:        LCALL POLL_LINK
                LCALL TICK_IDLE            ; count the quiet time while we wait
                LCALL SCAN_ONCE
                JNC GET_KEY
                LCALL FINISH_KEY
                MOV P0,A                   ; the last key code, for the P0 LEDs
                MOV IDLE_LO,#0             ; a key: start the quiet time again
                MOV IDLE_HI,#0
                JB F_SLEEP,GK_WAKE
                JNB F_HOLD,GK_DONE
                LCALL HOLD_SEND
                SJMP GET_KEY
GK_DONE:        RET

; THE KEY THAT WAKES THE SCREEN IS NOT ALSO TYPED.
;
; It is swallowed here and never returned to the caller, so pressing 1 on the
; home screen wakes the calculator instead of starting a sum with a 1 in it.
; Then, if the lock is on, the password is asked for - which is the whole reason
; the idle time is counted on this board rather than the other one.
GK_WAKE:        CLR F_SLEEP
                JNB F_PWON,GK_WAKE_OPEN
                LCALL PW_ENTRY
GK_WAKE_OPEN:   LCALL RESET_STATE          ; a locked screen clears the working,
                LCALL TX_NEWLINE           ; the same as C 6 does
                SJMP GET_KEY               ; and wait for a real key

; One timer-0 overflow, 71.1 ms. When enough of them have gone by with nothing
; pressed, put the display board's home screen up and remember that it is there.
;
; 00CH is the display board's "clear everything and go back to the idle screen"
; byte. It has always been understood over there; nothing used to send it.
TICK_IDLE:      JB F_SLEEP,TI_END          ; already asleep, stop counting
                JNB TF0,TI_END
                CLR TF0
                INC IDLE_LO
                MOV A,IDLE_LO
                JNZ TI_TEST
                INC IDLE_HI
TI_TEST:        MOV A,IDLE_HI
                CJNE A,#IDLE_LIMIT_H,TI_END
                MOV A,IDLE_LO
                CJNE A,#IDLE_LIMIT_L,TI_END
                SETB F_SLEEP
                MOV A,#TX_CLEAR
                LJMP SER_PUT
TI_END:         RET

; Read the back wire if the display board has said anything. It sends only two
; bytes, and they are seconds apart, so polling once per keypad scan is enough -
; RI holds the byte until it is collected.
;
; BK_RUN does not simply return. Whatever was waiting on a key - the main loop,
; or a half-open A, B or C menu - is abandoned by resetting the stack and
; jumping back to the main loop, which is the manual's "the menu is abandoned
; and nothing you were part-way through choosing is applied". The equation state
; is deliberately left alone, so it is still there when the screen comes back.
POLL_LINK:      JNB RI,PL_END
                CLR RI
                MOV A,SBUF
                CJNE A,#BK_HOLD,PL_RUN
                SETB F_HOLD
                RET
; "I am back."
;
; If we knew it was away, everything is as it was: the expression is left exactly
; where the user left it, which is the manual's promise about power save.
;
; If we did NOT know - no BK_HOLD ever arrived, because it was lost at power-up
; or the back wire is not fitted - then whatever was typed while that screen was
; up went into this board as well, and it is rubbish. The four password digits
; are the usual case: without this the first sum of the session came out as
; 12341+1= 12342. So the line is cleared instead of kept. It costs nothing when
; the link is healthy, because then F_HOLD is always set first.
PL_RUN:         CJNE A,#BK_RUN,PL_CLEAR
                MOV SP,#STACK_TOP
                JB F_HOLD,PL_RESUME
                SJMP PL_WIPE               ; we never heard the hold, so what is
PL_RESUME:      CLR F_HOLD                 ; on the line may not be ours
                LJMP MAIN_LOOP

; "I am back FROM A PASSWORD - throw your line away."
;
; This is the one that does not care whether we ever heard the hold, and that is
; the whole point of it. If BK_HOLD was lost at power-up - both chips leave reset
; together, and a byte sent before this board has finished SER_INIT arrives at a
; receiver that is not switched on yet - then the four password digits went into
; CURVAL as an ordinary number, the user's next key landed on the end of them,
; and the session's first sum came out as 12341+1= 12342. Every time after that
; it was right, because there was no second password screen. Waiting to be told
; about a hold we had already missed could never fix a fault whose whole cause
; was missing that message.
;
; The display board sends this twice, seconds apart, so one lost copy is free.
; THE DISPLAY BOARD HAS JUST STARTED UP, so the whole session starts again -
; and that includes the lock.
;
; Pressing RESET on the display board alone used to walk straight past the
; password: that chip reboots, but this one is still sitting in MAIN_LOOP, long
; past its own password check, so nothing asked again. The screen came back on
; an open calculator and the next key was typed into it.
;
; LINK_CLEAR is sent from the display board's MAIN_OPEN and from nowhere else,
; so this byte means "I have just come up" and nothing else. Treating it as the
; start of a session - clear the working, then ask for the password if the lock
; is on - makes a reset on either board do the same thing.
;
; THIS NEEDS THE BACK WIRE (display pin 11 -> keypad pin 10). Over a single
; forward wire this board has no way to learn that the other one restarted, and
; there is no substitute for being told. Without it, reset the KEYPAD board
; instead - that path never needed the wire and still does not.
PL_CLEAR:       CJNE A,#BK_CLEAR,PL_END
                MOV SP,#STACK_TOP
                CLR F_HOLD
                CLR F_SHOW
                CLR F_SLEEP
                LCALL RESET_STATE
; The C 8 setting is honoured here exactly as it is on this board's own reset.
; Nothing is forced: if the user switched the lock off it stays off, and both
; RESET buttons behave the same way as each other.
                JNB F_PWON,PL_NEW
                LCALL PW_ENTRY
                SJMP PL_NEW

PL_WIPE:        CLR F_HOLD
                LCALL RESET_STATE
PL_NEW:         LCALL TX_NEWLINE
                LJMP MAIN_LOOP
PL_END:         RET

; While the display board is locked or asleep every key goes across exactly as
; it is, except CLR: its lock screen rubs out a password digit on 008H, the same
; byte this board already uses for a backspace. Nothing else changes here.
HOLD_SEND:      CJNE A,#'*',HS_PUT
                MOV A,#TX_BACK
HS_PUT:         LJMP SER_PUT

; Debounce, wait for the key to come back up, then turn the key index in B into
; ASCII. Waiting for the release is what makes one press send one character.
FINISH_KEY:     MOV R5,#DEBOUNCE
                LCALL DELAY_MS
FK_RELEASE:     MOV KEY_BUS,#KEY_IDLE      ; all four drive lines low at once, so
                NOP                        ; any key at all holds a sense line
                MOV A,KEY_BUS              ; down and this loop keeps waiting
                ANL A,#0F0H
                CJNE A,#0F0H,FK_RELEASE
                MOV R5,#DEBOUNCE
                LCALL DELAY_MS
                MOV A,B
                MOV DPTR,#KEYMAP
                MOVC A,@A+DPTR
                RET

;===============================================================================
; PASSWORD LOCK
;-------------------------------------------------------------------------------
; Four digits, entered on this board's own keypad and never allowed near CURVAL.
; The display board is used only as a screen: the title goes on line 1 and the
; field on line 2, sent as an ordinary menu, so no new protocol byte is needed
; and no reply is expected. That is the point - it works over one wire.
;
;       ENTER PASSWORD
;       *___
;
; * rubs out a digit. Three wrong attempts cost a five-second wait, counted down
; on screen, which is the same rule the manual has always described.
;
; A WRONG PASSWORD DOES NOT PUT THE FIELD STRAIGHT BACK. It used to flash
; WRONG PASSWORD for half a second and then redraw ENTER PASSWORD with an empty
; field, which read as though nothing had happened - there was no sign of how
; many tries were left, and the message was gone before it could be taken in.
; The refusal now stays on screen, with the count, until a key is pressed:
;
;       WRONG PASSWORD          TOO MANY TRIES        <- on the third
;       Try again 2 left        Wait 5s
;
; That key is swallowed, so it dismisses the message and nothing else. Only then
; does the field come back.
;===============================================================================
; Read the C 8 setting back after a reset. See PW_STATE for why it is stored
; twice. Carry is not used; F_PWON is the answer.
PW_RESTORE:     MOV A,PW_STATE
                CPL A
                CJNE A,PW_MIRROR,PWR_COLD  ; the two disagree: a cold power-up
                MOV A,PW_STATE
                CJNE A,#PW_OFF_TAG,PWR_ON
                CLR F_PWON                 ; switched off, and still off
                RET
PWR_ON:         SETB F_PWON
                RET
PWR_COLD:       SETB F_PWON                ; nothing valid stored: arm the lock

; Write F_PWON out so the next reset can read it back. Falls out of PWR_COLD so
; that a cold start leaves a valid pair behind.
PW_SAVE:        MOV PW_STATE,#PW_OFF_TAG
                JNB F_PWON,PWS_MIRROR
                MOV PW_STATE,#PW_ON_TAG
PWS_MIRROR:     MOV A,PW_STATE
                CPL A
                MOV PW_MIRROR,A
                RET

PW_ENTRY:       MOV PW_TRY,#0
                CLR F_SLEEP                ; the lock screen owns the display
PWE_ASK:        MOV PW_CNT,#0
                MOV PW_SCRN,#0             ; the field is what is on screen
                LCALL PWE_PAINT
PWE_KEY:        LCALL PWE_GETKEY
                CJNE A,#'*',PWE_DIGIT
                MOV A,PW_CNT               ; CLR rubs out the last digit
                JZ PWE_KEY
                DEC PW_CNT
                LCALL PWE_DRAW
                SJMP PWE_KEY
PWE_DIGIT:      CLR C                      ; anything that is not 0..9 is ignored
                SUBB A,#'0'
                JC PWE_KEY
                MOV TMPA,A
                CLR C
                SUBB A,#10
                JNC PWE_KEY
                MOV A,PW_CNT
                CJNE A,#4,PWE_STORE        ; already four in: ignore
                SJMP PWE_KEY
PWE_STORE:      ADD A,#PW_BUF
                MOV R0,A
                MOV A,TMPA
                MOV @R0,A
                INC PW_CNT
                LCALL PWE_DRAW
                MOV A,PW_CNT
                CJNE A,#4,PWE_KEY          ; wait until all four are in
                LCALL PWE_CHECK
                JC PWE_OK
; THE REFUSAL GOES UP FIRST, AND RED BLINKS UNDERNEATH IT.
;
; Order matters here for two separate reasons.
;
; What it looks like: red is telling you about a message, so the message should
; already be on the screen when it lights. Asking for the blink first put two
; seconds of red against a password field that still showed four stars, and the
; refusal only appeared once red had gone out.
;
; What it costs: the display board blinks by blocking - it has no spare timer -
; so anything sent while it is blinking arrives at a board that is not reading.
; Its serial ring is 32 slots and this screen is 33 bytes. Painting first and
; then going silent for the whole blink means nothing is in flight during it.
;
; FOUR PWE_PAUSE calls, two seconds, because that is how long the blink lasts -
; ERR_HOLD on the display board is 8 quarter-seconds. Raise one and raise the
; other, or the tail of the next screen starts going missing again.
                INC PW_TRY
                MOV PW_SCRN,#1             ; WRONG PASSWORD owns the screen now
                LCALL PWE_PAINT
                MOV A,#TX_BADPW
                LCALL SER_PUT
                MOV R4,#4
PWE_RED:        LCALL PWE_PAUSE            ; 4 x 500 ms, and NOT ONE BYTE sent
                DJNZ R4,PWE_RED            ; while the blink is running
                MOV A,PW_TRY
                CJNE A,#3,PWE_RETRY
                LCALL PWE_WAIT             ; three wrong: sit out the lockout
                MOV PW_TRY,#0
                SJMP PWE_ASK

; One or two wrong so far. The refusal has already been on screen for the two
; seconds of the red blink; it is repainted once more and held a moment longer,
; then the field comes back on its own. No key is needed and none is swallowed:
; the next thing you press is already the first digit of the next attempt.
;
; The repaint is not decoration. One send can be lost - a partner board coming
; out of reset can fill the whole serial ring with framing junk, and a ring that
; is full drops what follows - and a refusal nobody sees is the fault this was
; meant to fix. By now the blink is over, so this one is safe to send.
PWE_RETRY:      LCALL PWE_PAINT
                LCALL PWE_PAUSE
                SJMP PWE_ASK

; ACCESS GRANTED on line 1, "Welcome back" on line 2.
;
; It used to go out as a plain NOTE, and a note is line 2 only - deliberately,
; so a menu confirmation cannot disturb a half-typed equation. But the lock
; screen is a MENU, and "ENTER PASSWORD" is its TITLE, sitting on line 1. So the
; welcome landed underneath the question and the screen read
;
;       ENTER PASSWORD                  instead of      ACCESS GRANTED
;       Welcome!                                        Welcome back
;
; - the board still asking for the password it had just accepted. Sending a menu
; instead replaces both rows, and TX_MCLOSE afterwards puts the calculator line
; back exactly as a menu close always does.
PWE_OK:         MOV A,#TX_MENU1
                LCALL SER_PUT
                MOV DPTR,#MSG_PWGRANT      ; line 1
                LCALL TX_STR
                MOV A,#TX_MSEP
                LCALL SER_PUT
                MOV DPTR,#MSG_PWOK         ; line 2
                LCALL TX_STR
                MOV A,#TX_NOTE2
                LCALL SER_PUT
; Green, now that ACCESS GRANTED is on the screen. The display board holds it
; for about a second, which is exactly the pause below, so the two run together
; and the welcome is not on screen any longer than it already was.
                MOV A,#TX_OKLED
                LCALL SER_PUT
                LCALL PWE_PAUSE            ; about a second to read it
                LCALL PWE_PAUSE
                MOV A,#TX_MCLOSE
                LJMP SER_PUT

; Put the current lock screen back. PWE_GETKEY repaints through this rather than
; through PWE_DRAW, so a repaint while WRONG PASSWORD is showing does not put
; the password field back over the top of it.
PWE_PAINT:      MOV A,PW_SCRN
                JNZ PWE_BADDRAW
;                                          ... falls into PWE_DRAW

; Draw the screen: "ENTER PASSWORD" on line 1, the field on line 2. A menu is
; used because a menu title is the one thing that owns line 1 without the
; equation line's trailing cursor.
PWE_DRAW:       MOV A,#TX_MENU1
                LCALL SER_PUT
                MOV DPTR,#MSG_PWASK
                LCALL TX_STR
                MOV A,#TX_MSEP
                LCALL SER_PUT
                MOV R2,#4
                MOV R3,#0
PWD_LOOP:       MOV A,R3
                CLR C
                SUBB A,PW_CNT
                JC PWD_STAR                ; already entered: a star
                MOV A,#'_'
                SJMP PWD_PUT
PWD_STAR:       MOV A,#'*'
PWD_PUT:        LCALL SER_PUT
                INC R3
                DJNZ R2,PWD_LOOP
                MOV A,#TX_NOTE2
                LJMP SER_PUT

; The refusal, sent the same way - a title for line 1 and a list for line 2:
;
;       WRONG PASSWORD
;       Try again 2 left
;
; Sixteen characters exactly, so it fills line 2 without scrolling. The count is
; 3 - PW_TRY, worked out here rather than stored, so it cannot fall out of step
; with the attempt counter the lockout is measured against.
PWE_BADDRAW:    MOV A,#TX_MENU1
                LCALL SER_PUT
                MOV DPTR,#MSG_PWBAD
                LCALL TX_STR
                MOV A,#TX_MSEP
                LCALL SER_PUT
                MOV DPTR,#MSG_PWRETRY
                LCALL TX_STR
                MOV A,#3
                CLR C
                SUBB A,PW_TRY
                ADD A,#'0'
                LCALL SER_PUT
                MOV DPTR,#MSG_PWLEFT
                LCALL TX_STR
                MOV A,#TX_NOTE2
                LJMP SER_PUT

; One key, straight off the keypad. Deliberately NOT GET_KEY: that routine works
; for the calculator and would forward the key over the wire.
;
; THE SCREEN IS REPAINTED ABOUT TWICE A SECOND WHILE THIS WAITS, and that is the
; whole of the fix for "the password screen only appeared after I pressed a key".
;
; PWE_DRAW used to be sent once and once only, and at power-up there is no
; guarantee anybody is listening when it goes. The display board holds its
; four-second banner before it reads a single byte; its serial ring is 32 slots
; and a partner board coming out of reset can fill the whole of it with framing
; junk before the real menu arrives, and a ring that is full drops everything
; that follows; and the two boards are not always switched on together at all -
; reset the display board on its own and it has missed the announcement for
; good. In every one of those cases the next PWE_DRAW is the one inside
; PWE_STORE, which only runs when a digit has been pressed. Hence the symptom:
; the banner clears to an empty calculator line, and ENTER PASSWORD appears only
; when a key is pressed - the key that has just been eaten as the first digit.
;
; Repainting costs nothing that matters. It is the same twenty-one bytes with
; the same content, and RX_MENUBEGIN does not clear the LCD, so a repaint over
; an identical screen is invisible - no flicker, and no state to get wrong.
; PW_CNT drives the field, so a repaint half way through an entry redraws
; exactly what was already there.
; THE LOCK SCREEN TIMES OUT TOO, on the same thirty seconds and the same
; timer 0 the calculator uses. Left at ENTER PASSWORD the board used to sit
; there for ever, because TICK_IDLE is only called from GET_KEY and the lock
; screen does not use GET_KEY. Now it is counted here as well, so the board goes
; back to the Group A / Calculator home screen whether it was locked or not -
; which is the whole point of a screen timeout.
;
; F_SLEEP means the same thing here as it does in the calculator: the home
; screen is up and the next key only wakes it. TICK_IDLE sets it and sends
; TX_CLEAR; the wake key is swallowed below and the lock screen is put back.
PWE_GETKEY:     MOV CNT1,#0                ; milliseconds since the last repaint
                MOV CNT2,#0                ; quarter-seconds since it
                MOV IDLE_LO,#0             ; and the quiet time starts now
                MOV IDLE_HI,#0
                CLR TF0
PWG_LOOP:       LCALL SCAN_ONCE
                JC PWG_HIT
                LCALL TICK_IDLE            ; the calculator's own counter
                MOV R5,#1
                LCALL DELAY_MS             ; about a millisecond per pass
                INC CNT1
                MOV A,CNT1
                CJNE A,#250,PWG_LOOP
                MOV CNT1,#0
                INC CNT2
                MOV A,CNT2
                CJNE A,#2,PWG_LOOP         ; two of them: about half a second
                MOV CNT2,#0
                JB F_SLEEP,PWG_LOOP        ; asleep: leave the home screen alone
                LCALL PWE_PAINT            ; whichever lock screen is up
                SJMP PWG_LOOP

PWG_HIT:        LCALL FINISH_KEY           ; the character comes back in A
                MOV IDLE_LO,#0             ; a key: start the quiet time again
                MOV IDLE_HI,#0
                JNB F_SLEEP,PWG_DONE
; Waking from the home screen. The key is swallowed - it wakes the screen and
; does nothing else, exactly as it does in the calculator - and the lock screen
; goes back up. A is discarded, so nothing has to be preserved past here.
                CLR F_SLEEP
                LCALL PWE_PAINT
                SJMP PWE_GETKEY
PWG_DONE:       RET

; A line-2 note, then close the menu so line 1 goes back.
PWE_NOTE:       MOV A,#TX_NOTE1
                LCALL SER_PUT
                LCALL TX_STR
                MOV A,#TX_NOTE2
                LCALL SER_PUT
                MOV A,#TX_MCLOSE
                LJMP SER_PUT

PWE_PAUSE:      MOV R5,#250
                LCALL DELAY_MS
                MOV R5,#250
                LJMP DELAY_MS

; Compare the four digits with PW_CODE. Carry = 1 means they match.
PWE_CHECK:      MOV R2,#0
PWC_LOOP:       MOV DPTR,#PW_CODE
                MOV A,R2
                MOVC A,@A+DPTR
                CLR C
                SUBB A,#'0'                ; '1' becomes the value 1
                MOV TMPB,A
                MOV A,R2
                ADD A,#PW_BUF
                MOV R0,A
                MOV A,@R0
                CJNE A,TMPB,PWC_FAIL
                INC R2
                MOV A,R2
                CJNE A,#4,PWC_LOOP
                SETB C
                RET
PWC_FAIL:       CLR C
                RET

; Five seconds counted down on line 2 after three wrong tries, with the ORANGE
; LED blinking once a second alongside it - on for the first half of each
; second, off for the second half. The LED is on the display board, so the two
; bytes are all this board can do about it; the timing stays here, where the
; countdown is.
PWE_WAIT:       MOV R4,#PW_LOCK_SECS
PWW_SEC:        MOV A,#TX_MENU1            ; a menu, not a note: the countdown
                LCALL SER_PUT              ; owns both rows, so line 1 says what
                MOV DPTR,#MSG_PWMANY       ; the wait is FOR instead of leaving
                LCALL TX_STR               ; whatever was there underneath it
                MOV A,#TX_MSEP
                LCALL SER_PUT
                MOV DPTR,#MSG_PWWAIT
                LCALL TX_STR
                MOV A,R4
                ADD A,#'0'
                LCALL SER_PUT
                MOV A,#'s'
                LCALL SER_PUT
                MOV A,#TX_NOTE2
                LCALL SER_PUT
                MOV A,#TX_WAITON
                LCALL SER_PUT
                LCALL PWE_PAUSE
                MOV A,#TX_WAITOFF
                LCALL SER_PUT
                LCALL PWE_PAUSE
                DJNZ R4,PWW_SEC
                MOV A,#TX_WAITOFF          ; never leave it lit on the way out
                LJMP SER_PUT

;===============================================================================
; KEY TEST
;-------------------------------------------------------------------------------
; Hold any key while pressing RESET on THIS board and it comes up here instead
; of in the calculator. It does not decode anything and it does not care what
; the display board is doing; it just shows the raw matrix, for ever.
;
; Line 1 is the key map itself, straight out of KEYMAP:
;
;       147*2580369#ABCD
;       ................
;
; Line 2 has one character per key, in the same order, so the column a mark
; appears in is directly under the key it belongs to. Press a key and its dot
; becomes an X.
;
; Read it like this:
;
;   the X appears under the key you pressed  the matrix is wired as the
;                                            circuit diagram says
;   the X appears under a DIFFERENT key      the map is transposed; the pattern
;                                            of which one tells you how
;   NOTHING happens, for four keys that      that row's sense line is not
;   form a ROW of the keypad                 reaching the chip
;   NOTHING happens, for four keys that      that column's drive line is not
;   form a COLUMN                            reaching the keypad
;
; The rows are R1..R4 on IC pins 5..8 = P1.4..P1.7, and P1.5, P1.6 and P1.7 are
; also MOSI, MISO and SCK. A programmer left plugged into the ISP header holds
; SCK and kills the whole of row 4 - the * 0 # D row - and nothing else.
;===============================================================================
; The map goes across as a menu TITLE and the marks as its option list. A menu
; title is the only thing that occupies line 1 without the equation line's
; trailing cursor, and the cursor would be a seventeenth character that pushed
; the map one column out of step with the marks underneath it.
KEY_TEST:       MOV A,#TX_MENU1
                LCALL SER_PUT
                MOV DPTR,#KEYMAP
                MOV R3,#16
KT_HDR:         CLR A
                MOVC A,@A+DPTR
                LCALL SER_PUT
                INC DPTR
                DJNZ R3,KT_HDR
                MOV A,#TX_MSEP             ; title done, the marks follow
                LCALL SER_PUT

; One pass of the whole matrix.
KT_LOOP:        MOV R1,#0
                MOV B,#0FEH
KT_COL:         MOV A,B
                ORL A,#0F0H                ; never drive the sense lines
                MOV KEY_BUS,A
                NOP
                MOV A,KEY_BUS
                MOV R2,A                   ; this column's four sense bits
                MOV R3,#4
                MOV R4,#010H               ; P1.4 first, then 20H, 40H, 80H
KT_ROW:         MOV A,R2
                ANL A,R4
                JZ KT_DOWN                 ; the sense line went low: key down
                MOV A,#'.'
                SJMP KT_PUT
KT_DOWN:        MOV A,#'X'
KT_PUT:         LCALL SER_PUT
                MOV A,R4
                RL A
                MOV R4,A
                DJNZ R3,KT_ROW
                MOV A,B
                RL A                       ; on to the next drive line
                MOV B,A
                INC R1
                CJNE R1,#4,KT_COL
                MOV A,#TX_NOTE2
                LCALL SER_PUT
                MOV R5,#100                ; about ten refreshes a second
                LCALL DELAY_MS
                LJMP KEY_TEST              ; title and marks together, for ever

; Drive each of the four lines low in turn and read the other four back. Carry
; = 1 with the key index (0..15) in B, or carry = 0 when nothing is down.
SCAN_ONCE:      MOV R1,#0
                MOV B,#0FEH                ; P1.0 low, the rest high
SO_ROW:         MOV A,B
                ORL A,#0F0H                ; never drive the sense lines
                MOV KEY_BUS,A
                NOP                        ; let the pin settle before reading
                MOV A,KEY_BUS
                ANL A,#0F0H
                CJNE A,#0F0H,SO_HIT
                MOV A,B
                RL A                       ; move the low bit to the next line
                MOV B,A
                INC R1
                CJNE R1,#4,SO_ROW
                CLR C
                RET
SO_HIT:         SWAP A                     ; bring the sense nibble down
                ANL A,#00FH
                MOV R0,#0
                JNB ACC.0,SO_FOUND
                INC R0
                JNB ACC.1,SO_FOUND
                INC R0
                JNB ACC.2,SO_FOUND
                INC R0
                JNB ACC.3,SO_FOUND
                CLR C                      ; it let go between the two reads
                RET
SO_FOUND:       MOV A,R1                   ; index = drive line x 4 + sense line
                RL A
                RL A
                ADD A,R0
                MOV B,A
                SETB C
                RET

;===============================================================================
; DELAY
;===============================================================================
; R5 milliseconds. R5, R6 and R7 are destroyed.
DELAY_MS:       MOV R6,#MS_LOOPS
DMS_OUT:        MOV R7,#US50_LOOPS
DMS_IN:         DJNZ R7,DMS_IN
                DJNZ R6,DMS_OUT
                DJNZ R5,DELAY_MS
                RET

;===============================================================================
; TABLES
;-------------------------------------------------------------------------------
; Index = drive line (P1.0..P1.3) x 4 + sense line (P1.4..P1.7).
;
; THIS TABLE IS COLUMN-MAJOR, AND THAT MATCHES THE CIRCUIT DIAGRAM. The diagram
; puts the COLUMNS on P1.0..P1.3 (pins 1-4, C1..C4) and the ROWS on P1.4..P1.7
; (pins 5-8, R1..R4). SCAN_ONCE drives the low nibble, so it walks along the
; columns, and the index it produces is
;
;       index = column x 4 + row
;
; which means the table has to be read DOWN the columns of the physical keypad,
; not along its rows:
;
;       index 0..3   = column 0, top to bottom   ->  1 4 7 *
;       index 4..7   = column 1                  ->  2 5 8 0
;       index 8..11  = column 2                  ->  3 6 9 #
;       index 12..15 = column 3                  ->  A B C D
;
; HOW TO TELL IF IT IS THE WRONG WAY ROUND. A transposed map is easy to
; misdiagnose, because index 0 and index 15 land on the same key either way -
; '1' and 'D' both still appear to work. The symptoms are that the password
; 1234 is refused but 1 4 7 2 is accepted, that 'A' clears the line instead of
; opening the arithmetic menu, and that '0' opens the logic menu.
;
; THE ONE-BOARD PROGRAM USES THE OTHER ORIENTATION. THAT IS NOT A CONTRADICTION.
;
; docs/1-my-group-one-board/combined_calculator.asm has a SCAN_ONCE identical to
; this one, instruction for instruction, and a row-major KEYMAP. Its own wiring
; header says why:
;
;       "Keypad rows  P2.0..P2.3      columns  P2.4..P2.7"
;
; Rows on the low nibble, so the index it builds is row x 4 + column and the
; table is read along the rows. That board drives the keypad from P2; this one
; uses P1, and the handwritten circuit diagram for it says the opposite -
; columns on P1.0..P1.3. Two different hookups, each with the table that matches
; it. Both are self-consistent.
;
; WHICH ONE THIS BOARD HAS IS SETTLED, and not by guesswork. The reported fault
; "1 + 1 answered 12342" proves it:
;
;   - the operand was 12341, i.e. the four password digits 1 2 3 4 followed by
;     the user's 1, so pressing 1 2 3 4 produced '1' '2' '3' '4';
;   - under a row-major wiring read through this column-major table, pressing
;     1 2 3 4 would produce '1' '4' '7' '2', and 'A' would come out as '*' and
;     clear the line instead of opening a menu. 12342 could never appear.
;
; So this board's keypad has its COLUMNS on P1.0..P1.3, the diagram is right,
; and KEYMAP_COL is the correct table. It follows that four dead keys that form
; the bottom row - * 0 # D - are a dead R4 sense line on P1.7, not a map fault.
;
; The other table is kept anyway, because one line is cheaper than an argument:
; hold any key while pressing RESET and read the key test. If the mark ever
; lands under the wrong key, switch and reassemble.
;===============================================================================
KEYMAP_COL:     DB '147*'          ; columns on P1.0..P1.3 - the circuit diagram
                DB '2580'
                DB '369#'
                DB 'ABCD'

KEYMAP_ROW:     DB '123A'          ; rows on P1.0..P1.3 - the one-board program
                DB '456B'
                DB '789C'
                DB '*0#D'

; <<<< THE SWITCH. Change KEYMAP_COL to KEYMAP_ROW and reassemble. Nothing else
; in either program changes, because the display board only ever sees the
; character this table produces.
KEYMAP         EQU KEYMAP_COL

HEXTAB:         DB '0123456789ABCDEF'

;===============================================================================
; OPERATOR SYMBOLS (sent as part of the equation; CLR removes the whole symbol)
;===============================================================================
; The arithmetic signs hug their operands - "12+34", "12x5=" - which is how the
; user manual draws every worked example, and it is also what keeps a long sum
; inside the twenty characters of the equation line. The LOGIC operations are
; words rather than signs, so they keep their spaces: "204 AND 170" would be
; unreadable as "204AND170".
SYM_ADD:        DB '+',0
SYM_SUB:        DB '-',0
SYM_MUL:        DB 'x',0
SYM_DIV:        DB '/',0
SYM_POW:        DB '^',0
SYM_MOD:        DB '%',0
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
SYM_ANS:        DB 'Ans',0
; The unary functions, written the way the manual draws them: the root in FRONT
; of its operand as "[sqrt]81", the square AFTER it as "12[2]". Both are real
; CGRAM characters on the display board, sent behind the TX_LIT escape because
; their codes, 008H and 009H, would otherwise be read as commands. Each still
; costs one column and one backspace - EQ_SEND_STR does not count the escape.
SYM_SQUARE:     DB TX_LIT,CH_SQ2,0
SYM_SQRT:       DB TX_LIT,CH_SQRT,0
SYM_TENPOW:     DB '10^',0
; NOT IS SPELT OUT, AND IT HAS TO BE.
;
; It used to be a tilde, and on the bench "NOT 9" came back as an arrow:
;
;       ->9=
;       246
;
; The answer was right - 246 IS the ones complement of 9 - but the operator was
; not what was pressed. The HD44780 does not hold the ASCII table people assume
; it does. Its standard ROM A00 matches ASCII from 20H to 7DH and then stops:
; 7EH, which is '~' in ASCII, is a RIGHT ARROW in that ROM, and 7FH is a left
; arrow. (5CH is the other one to know about - it prints as a yen sign, not a
; backslash. Nothing here uses it.)
;
; A custom character could have been spent on a tilde, but there is no need:
; the other six logic operations are already WORDS rather than signs, for the
; same readability reason that keeps their spaces, so NOT joins them. It is a
; prefix, so only the trailing space is wanted - "NOT 9", not " NOT 9".
;
; Four columns instead of one. Nothing else has to change: EQ_SEND_STR counts
; the symbol into OPSYMLEN as it sends it, so CLR still takes the whole thing
; off in one press.
SYM_NOT:        DB 'NOT ',0

;===============================================================================
; MENU LISTS
;-------------------------------------------------------------------------------
; Each menu is TWO zero-terminated strings: the TITLE, which the display board
; puts on line 1, and the OPTION LIST, which it scrolls through the sixteen
; columns of line 2. MENU_SHOW sends both from one DPTR, because TX_STR stops on
; the 0 between them. Nothing has to be counted by hand.
;
; The titles are the ones the user manual draws, and each is 15 characters so
; that the "*< D>" reminder sits at the right-hand end of the line: * and D are
; the scroll keys while a menu is open.
;
; KEEP EACH LIST AT 96 CHARACTERS OR FEWER. That is OUT_MAX on the display
; board, the buffer line 2 is drawn from, and anything past it is quietly
; dropped as it arrives. Nothing hangs - the 006H that ends the menu is a
; control byte and gets through regardless - but the options that fell off the
; end can never be scrolled to, because they were never stored. An early version
; of this pair had a 48-byte buffer and a 79-character list, so options 8, 9
; and 0 were unreachable on the other board's screen.
;
; The lists are spaced out rather than crammed together, because "4NAND5NOR" is
; unreadable through a sixteen-character window. The first sixteen characters of
; each one are exactly the window the manual shows for that menu.
;
; The square root and the superscript two are CGRAM characters on the display
; board, so they travel behind the TX_LIT escape - see the note on SYM_SQRT.
;===============================================================================
;                 1. +   2. -   3.        = the first window, as the manual draws it
AMENU_TEXT:     DB 'A: Math   *< D>',0
                DB '1. +   2. -   3. x   4. /   5. x^y   6. %   7. x'
                DB TX_LIT,CH_SQ2,'   8. ',TX_LIT,CH_SQRT,'x   9. 10^x',0

;                 1. AND   2. OR         = the first window
BMENU_TEXT:     DB 'B: Logic  *< D>',0
                DB '1. AND   2. OR   3. XOR   4. NAND   5. NOR   6. XNOR   7. NOT',0

MSG_SCR1:       DB 'Scroll: MANUAL',0
MSG_SCR2:       DB 'Scroll: AUTO',0
; The three bases are exclusive now, so only the ON forms are ever shown: there
; is no state in which a base is "off" and no other one is on.
MSG_BINON:      DB 'Base: BINARY',0
MSG_DECON:      DB 'Base: DECIMAL',0
MSG_HEXON:      DB 'Base: HEX',0
; How a finished sum is laid out - C A. Two rows is what the calculator starts
; in; one row is the thing you go to the menu for.
MSG_ROWS1:      DB 'Answer: 1 ROW',0
MSG_ROWS2:      DB 'Answer: 2 ROWS',0
MSG_PRANKON:    DB 'Prank: ON',0
MSG_PRANKOFF:   DB 'Prank: OFF',0
MSG_CLEARED:    DB 'Cleared',0
; The password lock. PW_CODE is the password itself - change it here.
MSG_PWASK:      DB 'ENTER PASSWORD',0
MSG_PWBAD:      DB 'WRONG PASSWORD',0
; The unlock screen, a title and a line under it - see PWE_OK for why it is not
; a note.
MSG_PWGRANT:    DB 'ACCESS GRANTED',0
MSG_PWOK:       DB 'Welcome back',0
; The lockout screen. MSG_PWMANY is the title on line 1 and MSG_PWWAIT the
; countdown on line 2, so "Too many." no longer has to be squeezed in front of
; the seconds.
MSG_PWMANY:     DB 'TOO MANY TRIES',0
MSG_PWWAIT:     DB 'Wait ',0
; The refusal. "Try again " + a digit + " left" is exactly sixteen characters,
; the full width of line 2 and no more.
MSG_PWRETRY:    DB 'Try again ',0
MSG_PWLEFT:     DB ' left',0
MSG_PWONMSG:    DB 'Password: ON',0
MSG_PWOFF:      DB 'Password: OFF',0
MSG_PWDIS:      DB 'Password is OFF',0
PW_CODE:        DB '1234'

; The C menu, in the order the user manual gives. It is the best thing on the
; board for showing scrolling off: it can never fit, whatever settings are used.
;                 1. Manual 2. Au       = the first window
; 91 characters. OUT_MAX on the display board is 96 and anything past it is
; dropped AS IT ARRIVES, so an option that falls off the end can never be
; scrolled to. The old " Scroll: " heading in front of options 1 and 2 was
; given up to make room for "A. Rows" - the two words are worth more than the
; one heading, and 1 and 2 still say Manual and Auto themselves.
CMENU_TEXT:     DB 'C: Menu   *< D>',0
                DB '1. Manual 2. Auto 3. Bin 4. Dec 5. Hex 6. Lock '
                DB '7. Prank 8. Pass 9. 1-Line 0. 2-Line A. Rows',0

; The base is named on the END OF LINE 1, after the sum as it was typed, so that
; line 2 can be the bit pattern and nothing else. "1+1= (HEX)" over "0002" reads
; as one sentence; "h0002" on its own does not. There is no " = " in front of
; either of these any more: the equation already ends in its own '=', put there
; by EQ_PUT_EQUALS, and a second one read as a typing fault.
TXT_INHEX:      DB ' (HEX)',0
TXT_INBIN:      DB ' (BIN)',0

;===============================================================================
; ERROR MESSAGES
;-------------------------------------------------------------------------------
; Every one starts "ERR", which is how the display board knows to light its red
; LED and give the message the whole of line 2. No extra protocol byte needed.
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

;===============================================================================
; UGEA2633 MICROPROCESSOR & MICROCONTROLLER SYSTEM       June 2026 Session
; PART 1 TOPIC 2 - CALCULATOR (DISPLAY)                  Part 2 receiving board
;-------------------------------------------------------------------------------
; Target : AT89S52, 11.0592 MHz, MCU 8051 IDE assembler
;
; This board is the DISPLAY half of the calculator and nothing else. It holds no
; operands, does no arithmetic and has no keypad. It receives the equation as it
; is being keyed in on the partner group's Topic 1 board, and then the result
; that board works out, and it puts both on the LCD - which is exactly what the
; assignment asks of the display half in part 2:
;
;   "The Calculator (Display) must be able to display all equations keyed in
;    from the keypad and then the calculated results from the Calculator
;    (Input & Computing)."
;
; Every number that appears on this screen was computed on the OTHER board. If
; you unplug the serial wire mid-demonstration, this board carries on running
; and simply stops being told anything - which is the clearest way to show an
; assessor where the boundary between the two groups actually is.
;
; THE LINK ---------------------------------------------------------------------
; TWO wires, one each way:
;
;   Topic 1 board pin 11 (TxD, P3.1)  ---->  this board pin 10 (RxD, P3.0)
;   Topic 1 board pin 10 (RxD, P3.0)  <----  this board pin 11 (TxD, P3.1)
;
; The two boards also need their grounds joined.
;
; The forward wire carries the equation and the answer, and is the whole of the
; assignment's requirement. The BACK wire carries two bytes and nothing else:
; "I am locked or asleep" and "I am back". It exists because THIS board owns the
; password screen and the power-save screen, and it is therefore the only
; board that knows when the screen has stopped belonging to the calculator. The
; partner board has the keypad but no way to find that out, so without the back
; wire it counted the four password digits as a number being typed and treated
; the key that woke the display as input. Two bytes on a second wire are what
; make the user manual's "your expression is exactly where you left it" true.
;
; 9600 baud, 8 data bits, no parity, 1 stop bit. BOTH boards must run an
; 11.0592 MHz crystal - 0FDH below is the timer 1 reload that divides that clock
; to 9600. On a 12 MHz crystal the same reload gives about 8929 baud, roughly
; 7 % out, and every character arrives corrupted.
;
; The wire runs one way only. This board has no way to say "wait", and it spends
; whole seconds at a time inside DELAY_MS during the pattern animation, so bytes
; WILL arrive while it is busy. The serial interrupt collects them into a ring
; buffer and the main loop reads them back at its own pace.
;
; Wiring ----------------------------------------------------------------------
; LCD D0..D7   P1.0..P1.7 (pins 1-8)    LCD RS/RW/E  P3.5/P3.6/P3.7 (pins 15-17)
; Serial in    P3.0 RxD   (pin 10)      from the Topic 1 board's pin 11
; Serial out   P3.1 TxD   (pin 11)      to   the Topic 1 board's pin 10
; Indicators   P2.0..P2.3 (pins 21-24)  ACTIVE HIGH
;
; P2.0  RED    ANY ERROR, one slow blink of about two seconds - long enough to
;              still be lit while the message it came with is read. A result
;              that arrived beginning "ERR" - divide by 0, overflow, syntax, out
;              of range, 8-bit only - and a password refused on the partner
;              board's lock screen both light it once and let it go out again.
;              Length is ERR_HOLD
; P2.1  ORANGE equation finished, waiting for the Topic 1 board to answer. Also
;              BLINKS once per second through the password lockout, so three
;              wrong tries are counted out on the LED as well as on the screen
; P2.2  GREEN  SUCCESS, about a second - length is OK_HOLD. A finished
;              calculation is on screen, a C-menu choice was applied, or the
;              password was accepted - ACCESS GRANTED
; P2.3  BLUE   board powered and listening. Lit at MAIN and never cleared again,
;              so it stays on for the whole session
;
; LCD pin 1 GND, pin 2 VCC, pin 3 contrast potentiometer wiper,
; pin 15 backlight +, pin 16 backlight -.
;
;===============================================================================
; TOPIC 2 FEATURE MAP
;-------------------------------------------------------------------------------
; Basic 1: string of characters or symbols, 1 line .. STRING_ONE, on their C 9.
;          A genuine one-line display: the function set is re-sent with N = 0,
;          so the controller stops driving the second row altogether.
; Basic 2: display data from an input ................ RX_PRINT / SHOW_EQUATION.
;          Every key pressed on the partner board appears here as it is typed.
;
; Extra 1: string of symbols on 2 lines .............. STRING_TWO (N = 1), C 0
; Extra 2: patterns .................................. JOKE_DEMO, a bar that
;          grows through four custom CGRAM heights, then a face and a heart
; Extra 3: auto scrolling ............................ TICK_SCROLL, which drives
;          a long result AND every menu option list through the same window
; Extra 4: manual scrolling .......................... RX_LEFT / RX_RIGHT, the
;          same two bytes in a result and in a menu
; Extra 5: own ideas - a start-up PASSWORD LOCK with a reset-proof cooling-off
;          period; a power-save screen that locks like a phone; eight custom
;          characters; four indicator LEDs; error results recognised and shown
;          in red; and a finished sum laid out on ONE line whenever it fits,
;          falling back to two only when it does not
;
; The password is worth a minute in the viva. It is entered on the PARTNER
; board's keypad and arrives here as ordinary ASCII, so a board with no keys of
; its own still has a lock. Three wrong tries start a five-second cooling-off
; period with the ORANGE LED flashing once per second remaining - count the
; flashes and you know the wait without reading the screen. The countdown is
; kept in PW_STATE alongside a ones-complement mirror in PW_MIRROR, so it
; survives the RESET button: press reset during the lockout and MAIN finds the
; part-served counter and makes you finish it.
;
; And it is the password that the second wire is for. While the lock screen or
; the power-save screen is up this board sends BK_HOLD, and the partner board
; forwards its keys without letting them change anything of its own; BK_RUN
; hands the keypad back. Without it the four password digits were also counted
; over there as a number being typed, and the key that woke the display was
; taken as input as well.
;
; The one-line layout is worth a sentence too. "12+34= 46" is one statement and
; belongs on one row, so RX_ANSEND appends the result to the equation and leaves
; line 2 blank. It measures first and only splits across two rows when the two
; together are wider than the fifteen columns line 1 can show. The layout is
; decided from the actual text every time - there is no mode to set and nothing
; to get out of step. A two-row result is then the one that scrolls.
;
; The MENUS are the best place to watch scrolling. All three - the partner
; board's A, B and C - arrive here as a title for line 1 and an option list for
; line 2, and that list can never fit: the C one is 92 characters through a
; sixteen-character window. Same window, same VIEW_POS, same two keys as a long
; answer, so one piece of code covers both marked scrolling functions.
;
;===============================================================================
; THE PROTOCOL - what the Topic 1 board has to send
;-------------------------------------------------------------------------------
; This is the framing already used by this project's v1 boards, with two extra
; bytes for scrolling. Anything not listed is ignored, so a partner board that
; sends only the plain characters still produces a usable display.
;
;   002H            start a new equation and clear the screen
;   printable ASCII append to the equation, and show it immediately
;   007H <byte>     the byte AFTER it is text whatever its value. This is how
;                   the CGRAM square-root and superscript-two characters, which
;                   live at 008H and 009H, reach the screen down a wire whose
;                   low codes are otherwise commands
;   008H            rub out the last equation character (their CLR key)
;   '='             end of the equation; this board shows "Computing..."
;   003H            everything after this byte is the RESULT
;   printable ASCII result characters
;   00DH            result complete - show it, scroll it, light the LED
;   00CH            clear everything and go back to the idle screen
;
;   005H .. 006H    a plain NOTE: one line of text for line 2 only, leaving the
;                   equation on line 1 alone. Their menu confirmations
;   004H .. 00BH .. 006H   a MENU: title, separator, option list. The title goes
;                   on line 1 and the list scrolls on line 2, which is the
;                   layout the user manual draws for all three menus
;   012H            the menu is closed - put line 1 and line 2 back
;   01BH / 01CH     line 2 prompt: "Enter number" / "Enter 2nd value"
;
;   00EH            scroll the line-2 window LEFT      (their * key)
;   00FH            scroll the line-2 window RIGHT     (their D key)
;   010H            select MANUAL scrolling   ) the C menu sets these, so a
;   011H            select AUTO scrolling     ) partner board need not send them
;
; ... and going BACK, on the second wire, two bytes and no more:
;
;   001H            this board is locked or asleep. Keys still arrive, because
;                   they are the password, but the partner board must not let
;                   them change anything of its own
;   002H            this board is back. Resume; abandon any open menu
;
; Only the first group is needed for a working display. Everything else is what
; the two boards agreed so that the pair behaves exactly like the single-board
; calculator the user manual describes.
;
; While the PASSWORD screen is up none of the above applies: the plain digits
; '0'..'9' are password characters and 008H rubs one out. Everything else is
; ignored until the lock opens. The partner board is told, with 001H, that this
; is where its keys are going - that is the whole job of the second wire, and it
; is what stops those four digits being counted over there as a number.
;
; A full exchange for 12 + 34:
;   002H
;   '1' '2' '+' '3' '4'              (sent one at a time, as they are keyed)
;   '='
;   003H '4' '6' 00DH
;
; Being forgiving on purpose: if a printable character turns up when no 002H has
; been seen, this board starts an equation anyway. The partner board is still
; being written, and a missing start byte should not produce a blank screen in
; front of an assessor.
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
;   LCALL throughout rather than ACALL, which cannot leave its own 2K page
;
; The serial interrupt is the only interrupt used. SER_ISR saves ACC, PSW and R0
; and touches nothing else. R0 is pushed by its direct address, 000H, which is
; the byte bank 0 keeps R0 in - there is no PUSH R0 instruction.
;===============================================================================

LCD_BUS        EQU P1
LED_BUS        EQU P2             ; the four indicators, active HIGH

LED_ERROR      BIT P2.0           ; red    - pin 21
LED_WAIT       BIT P2.1           ; orange - pin 22
LED_OK         BIT P2.2           ; green  - pin 23
LED_POWER      BIT P2.3           ; blue   - pin 24
LCD_RS         BIT P3.5           ; pin 15 to LCD pin 4
LCD_RW         BIT P3.6           ; pin 16 to LCD pin 5
LCD_EN         BIT P3.7           ; pin 17 to LCD pin 6

; Serial ----------------------------------------------------------------------
; Timer 1 in mode 2 (8-bit auto-reload) reloading 0FDH = -3 gives 9600 baud from
; an 11.0592 MHz crystal with SMOD left at 0.
SER_RELOAD     EQU 0FDH
SER_TMOD       EQU 020H           ; timer 1, mode 2, timer (not counter)
SER_SCON       EQU 050H           ; UART mode 1, receiver enabled

; The ring buffer is 32 slots, 80H..09FH, reached through @R0. Its two indices
; live in the LOWER half instead, so they can be addressed directly: that keeps
; the interrupt short, since CJNE can compare against a direct address but has
; no form that compares against @R0.
;
; Upper RAM is 80H..0FFH, 128 bytes in total, and it is SHARED: the ring takes
; the first 32 and OUT_BUF, the line-2 text buffer, takes the remaining 96. The
; ring was cut from 64 to 32 to give OUT_BUF the room it needs for the partner
; board's longest option list - see OUT_BUF below.
;
; Why 32 and not 16: headroom, not a measured failure. Be honest about this if
; asked in the viva. Simulation with a 16-slot ring passed every test here just
; as this one does, so 16 is demonstrably enough for the traffic the partner
; board actually produces. 32 costs nothing extra once OUT_BUF has its 96.
;
; The margin is worth having because this board blocks for a long time in places
; - PW_OK spends about 1.1 seconds blinking the welcome, SUCCESS_SIGNAL a
; second, the pattern animation several - while the partner board sends a menu
; or an answer as one unbroken burst. At 9600 baud a byte lands every
; millisecond, so a long enough stall against a short enough ring would lose the
; tail of a burst.
SER_RING       EQU 080H           ; 32 bytes, 80H..09FH
SER_MASK       EQU 01FH           ; wraps both indices inside those 32

; Protocol bytes --------------------------------------------------------------
RX_START       EQU 002H           ; begin a new equation
RX_RESULT      EQU 003H           ; begin the result
; A NOTE is text for line 2 that is not a result: the Topic 1 board's one-line
; confirmations, such as "Scroll: AUTO" or "Cleared". Line 1 is left alone and
; no LED fires, so a confirmation never disturbs a half-typed equation.
;
; A MENU is the bigger form of the same thing, and it owns both rows: a title
; for line 1 and an option list that scrolls along line 2. That is the layout
; the user manual draws for the A, B and C menus alike.
RX_MENU1       EQU 004H           ; begin a menu - the title follows
RX_NOTE1       EQU 005H           ; begin plain note text
RX_NOTE2       EQU 006H           ; end of a note or of a menu
RX_LIT         EQU 007H           ; the NEXT byte is text, whatever its value
RX_BACK        EQU 008H           ; rub out one equation character
RX_MSEP        EQU 00BH           ; end of the menu title, option list follows
RX_CLEAR       EQU 00CH           ; clear everything
RX_END         EQU 00DH           ; result complete
RX_SCRL        EQU 00EH           ; scroll left
RX_SCRR        EQU 00FH           ; scroll right
RX_MCLOSE      EQU 012H           ; the menu is closed - restore both lines
RX_P1          EQU 01BH           ; line 2 prompt: "Enter number"
RX_P2          EQU 01CH           ; line 2 prompt: "Enter 2nd value"

; The two bytes this board sends BACK on the second wire. Nothing else ever
; goes out of P3.1.
BK_HOLD        EQU 001H           ; locked or asleep - the keypad is not ours
BK_RUN         EQU 002H           ; back; the partner board may resume as it was
BK_CLEAR       EQU 003H           ; back, and START A FRESH LINE over there.
;
; BK_CLEAR is the one that matters at power-up. Coming back from a PASSWORD is
; not the same as coming back from a nap: everything typed on the partner board
; while the lock screen was up was the password, not a number, so its line has
; to be wiped rather than resumed.
;
; It deliberately does NOT depend on that board having heard the BK_HOLD first.
; If the hold was lost - both chips leave reset together, and a byte sent before
; the partner has finished SER_INIT lands on a receiver that is not listening -
; then it counted the four password digits as an operand, and the session's
; first sum came out as 12341+1= 12342. Waiting for a hold that never arrived is
; exactly what made that a FIRST-TIME-ONLY fault. This byte fixes it whether the
; hold arrived or not, and it is sent twice, seconds apart, so losing one copy
; costs nothing.
; The C menu itself lives on the Topic 1 board, because three of its options -
; binary, decimal and hexadecimal - change how the ANSWER TEXT is built, and
; that board owns the number. The wire runs one way, so this board could never
; tell it that a base had been switched. The options that are purely about the
; display are forwarded here instead, one byte each:
RX_MANUAL      EQU 010H           ; C 1 - manual scrolling
RX_AUTO        EQU 011H           ; C 2 - automatic scrolling
RX_ROWS1       EQU 013H           ; C A - a finished sum on ONE row
RX_ROWS2       EQU 014H           ; C A - on TWO rows, which is the default
; The orange LED, asked for by the partner board during the password lockout.
; That board owns the lock screen and the five-second countdown but has no LED
; of its own, and the manual promises one blink per second of the cooling-off
; period, so it asks for the blinks and this board makes them.
RX_WAITON      EQU 01DH           ; orange on
RX_WAITOFF     EQU 01EH           ; orange off
; The RED LED, asked for by the partner board when a password is refused.
;
; Red means "any error", and every error this board ever saw was a RESULT
; beginning "ERR" - IS_ERROR reads those three letters off the front of it and
; no extra byte was needed. A refused password is not a result: the lock screen
; lives on the partner board and arrives here as a MENU, so there was nothing
; for IS_ERROR to recognise and red stayed dark through every wrong attempt.
;
; It gets the SAME single blink as every other error, through ERROR_SIGNAL, so
; red means one thing and looks the same however the error arose. The partner
; board puts the refusal on the screen FIRST and then goes quiet for the whole
; two seconds the blink lasts, so red is lit underneath a message that is
; already up and nothing is sent to a board that is not reading.
RX_BADPW       EQU 016H           ; one red blink - a password was refused
; And the green one, for a password that was ACCEPTED. The lock screen lives on
; the partner board now, so the unlock it used to blink for happens over there.
RX_OKLED       EQU 01FH           ; one green flash - the password was accepted
RX_LOCK        EQU 015H           ; C 6 - lock the calculator now
RX_PWTOG       EQU 017H           ; C 8 - password on / off
RX_LINE1       EQU 018H           ; C 9 - one-line string screen
RX_LINE2       EQU 019H           ; C 0 - two-line string screen
RX_JOKE        EQU 01AH           ; the prank screen, in place of an answer

; Receive states --------------------------------------------------------------
ST_IDLE        EQU 0              ; nothing on screen; the home face is showing
ST_EQ          EQU 1              ; collecting the equation
ST_WAIT        EQU 2              ; '=' seen, waiting for the answer
ST_ANS         EQU 3              ; collecting a result, a note or a menu list
ST_DONE        EQU 4              ; result on screen, possibly scrolling
ST_MENU        EQU 5              ; a menu is open and its list may scroll
ST_TITLE       EQU 6              ; collecting a menu title

; Scroll modes. There is deliberately no "off": a result longer than the screen
; has to be reachable somehow, so the only real choice is who moves the window.
SCR_MANUAL     EQU 1              ; the partner board's * and D drive it
SCR_AUTO       EQU 2              ; it walks along by itself

; LCD commands ----------------------------------------------------------------
CMD_FUNC       EQU 038H           ; 8-bit bus, 5x8 font, TWO display lines
; The same function set with N cleared. On a 16x2 module the controller then
; drives only the top row - the bottom row is not blanked, it stops being
; multiplexed at all. That is what makes DEMO_ONE a real one-line display.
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
CH_SQRT        EQU 008H
CH_SQ2         EQU 009H
CH_BAR1        EQU 00AH           ; wave/bar glyphs, 1 to 7 rows tall
CH_BAR3        EQU 00BH
CH_BAR5        EQU 00CH
CH_BAR7        EQU 00DH
CH_SMILE       EQU 00EH
CH_HEART       EQU 00FH

; Bit flags (byte 20H is bit addressable) -------------------------------------
F_ERR          BIT 000H           ; the result that arrived was an error message
F_NOTE         BIT 001H           ; line 2 is holding a note, not a result
F_SLEEP        BIT 002H           ; the power-save screen is showing
F_TXDONE       BIT 003H           ; the byte being sent on the back wire has gone
F_LIT          BIT 004H           ; the next byte is text, whatever its value
F_P2           BIT 005H           ; the partner board wants a second operand
F_MENU         BIT 006H           ; the note being received is a menu, not a
                                  ; confirmation, so it owns line 1 as well
F_1ROW         BIT 007H           ; C A: put a finished sum on ONE row when it
                                  ; fits. CLEAR IS THE DEFAULT and means two
                                  ; rows - equation above, answer below

; Internal RAM ----------------------------------------------------------------
;   00H..07H  register bank 0 (R0..R7)
;   08H..1FH  stack - SP starts at 07H, the power-up default
;   20H       bit flags
;   21H..2FH  variables below
;   30H..43H  equation buffer, 20 bytes
;   44H..47H  password digits      48H  attempt counter
;   49H..4AH  serial ring head and tail
;   4BH..5AH  menu title buffer    5BH  its length
;   7EH..7FH  password state and its mirror
;   80H..09FH serial ring buffer, 32 bytes    ) upper RAM,
;   0A0H..0FFH result / error / menu buffer, 96 bytes ) @R0 / @R1 only
; Only register bank 0 is used, so the stack cannot collide with banks 1..3.
STACK_TOP      EQU 007H
RX_STATE       EQU 021H
EQ_LEN         EQU 022H           ; characters in the equation buffer
OUT_LEN        EQU 023H           ; characters in the result buffer
VIEW_POS       EQU 024H           ; scroll window offset
SCR_MAX        EQU 025H           ; largest useful VIEW_POS
SCR_MODE       EQU 026H           ; SCR_MANUAL or SCR_AUTO
TMPA           EQU 027H
TMPB           EQU 028H
CNT1           EQU 029H
CNT2           EQU 02AH
IDLE_LO        EQU 02BH           ; idle counter, for the carousel
IDLE_HI        EQU 02CH
TICK           EQU 02DH           ; auto-scroll step timer
PEND_BYTE      EQU 02EH           ; byte read early, not yet acted on
SAVE_STATE     EQU 02FH           ; the state a note or a menu interrupted

EQ_BUF         EQU 030H           ; 20 bytes: 30H..43H
EQ_MAX         EQU 20
; The answer / error / menu buffer lives in UPPER RAM. Every access to it
; already goes through @R0 or @R1 - OUT_CHAR, RENDER_OUT, IS_ERROR and
; EQ_APPEND_ANS - so it does not need to be in the lower half, and putting it up
; here is what makes 96 bytes affordable.
;
; 96 bytes, not 64. Line 2 carries three different things - an answer, an error
; message and the Topic 1 board's menu - and the menu is much the longest. Now
; that the menus are spelled out the way the user manual prints them ("1. AND
; 2. OR   3. XOR ..." rather than "1AND 2OR 3XOR") the C list is 92 characters
; and the A list 67, so 64 would have cut the tail off both.
;
; Nothing breaks when a note is longer than this: OUT_CHAR quietly ignores the
; overflow and the framing byte that ends it still arrives, because that is a
; control byte and never goes through the buffer at all. What is lost is simply
; the tail of the text - and it is lost invisibly, because the options that fell
; off the end can never be scrolled to. An early version of this pair had a
; 48-byte buffer and a 79-character list, so C-menu options 8, 9 and 0 were
; unreachable. Keep OUT_MAX at or above the longest list in test_input.asm.
OUT_BUF        EQU 0A0H           ; 96 bytes: 0A0H..0FFH
OUT_MAX        EQU 96

; Password lock ---------------------------------------------------------------
; The four digits are collected separately from the equation buffer, so a lock
; coming up in the middle of a half-typed sum cannot damage it.
PW_BUF         EQU 044H           ; 4 bytes: 44H..47H
PW_TRIES       EQU 048H           ; wrong attempts so far (0..3)

; The serial ring indices, kept in the lower half so they can be addressed
; directly. See the ring buffer note above.
SER_HEAD       EQU 049H           ; where SER_ISR will write next
SER_TAIL       EQU 04AH           ; where SER_GET will read next

; The menu title, kept apart from everything else. A menu can be opened half way
; through typing, and the manual promises the equation is still there when the
; menu closes, so the title must not borrow EQ_BUF the way the password borrows
; DIGBUF on the single-board version. Sixteen bytes is the whole width of line 1.
TITLE_BUF      EQU 04BH           ; 16 bytes: 4BH..5AH
TITLE_MAX      EQU 16
TITLE_LEN      EQU 05BH

; WHICH FUNCTION SET THE CONTROLLER IS HOLDING. 1 = N = 1, both rows driven;
; 0 = N = 0, a real one-line display with the bottom row not multiplexed at all.
; LCD_ONE and LCD_TWO read it so that asking for a mode already in force costs
; NOTHING - the function set is only ever sent on a real change. That is what
; stops one-line mode paying for a three-command reconfigure on every single
; draw, which is most of what made C 9 and C 0 feel slow.
LCD_LINES      EQU 05CH

; Password state that has to survive the RESET button -------------------------
; Internal RAM keeps its contents through a reset for as long as VCC stays up -
; only a real power cut scrambles it. So the state is stored twice: PW_STATE and
; PW_MIRROR, which is its ones complement. If the two still agree at start-up
; this was a warm reset and the state is genuine; if they do not, the board was
; just powered on and the bytes are random rubbish.
;
; That is what stops the RESET button being used to escape the cooling-off
; period: the seconds still to serve live in PW_STATE and are found again on the
; way back up.
PW_STATE       EQU 07EH           ; bit 7    = password enabled
                                  ; bits 0-3 = lockout seconds still to serve
PW_MIRROR      EQU 07FH           ; NOT PW_STATE
PW_BIT_ON      EQU 080H           ; the "password enabled" bit inside PW_STATE

; THE PASSWORD LOCK MOVED TO THE PARTNER BOARD, so this is 000H = OFF.
;
; This board has the screen but not the keys. It could only ever be told about
; the password digits after the other board had already counted them as a
; number, and the only way to stop that was BK_HOLD on the second wire. With no
; wire, or with that byte lost in the power-up race, the digits stayed in the
; partner's operand and the session's first sum came out as 12341+1= 12342.
;
; The board holding the keypad has to own the lock screen. It does now, in
; PW_ENTRY, and it uses this board as a plain screen through the ordinary menu
; bytes - so it needs nothing back and works over one wire.
;
; Everything below (PW_LOCK, PW_SHOW, PW_CHECK, PW_SERVE, PW_TOGGLE) is left in
; place and still works; with this at 000H nothing calls it at start-up.
PW_DEFAULT     EQU 000H
PW_LOCK_SECS   EQU 5              ; cooling-off seconds after three wrong tries

; Timing ----------------------------------------------------------------------
; HOW LONG THE TWO ANSWER LEDS STAY LIT, in quarter-seconds. Change them here
; and nowhere else; ERROR_SIGNAL and SUCCESS_SIGNAL both count in 250 ms steps.
;
; Red is deliberately the SLOWER of the two. Green confirms something you asked
; for and already expected, so a second is enough to catch; red is telling you
; something went wrong that you did not expect, and has to hold long enough to
; pull your eye to it and to still be lit while you read the message it came
; with. At a second it was over before it had been noticed.
;
; ONE THING TO KEEP IN STEP. The partner board stays silent for two seconds
; after asking for a red blink, because this board cannot read the wire while it
; is blinking - see PWE_STORE over there. Raising ERR_HOLD past 8 means raising
; that wait to match, or the tail of the screen behind the blink is lost.
ERR_HOLD       EQU 8              ; red   - 8 x 250 ms = about two seconds
OK_HOLD        EQU 4              ; green - 4 x 250 ms = about one second

; MS_LOOPS 1 for a fast simulation; 20 for the real 11.0592 MHz board.
MS_LOOPS       EQU 20
US50_LOOPS     EQU 23
MS2_LOOPS      EQU 40

; Main-loop passes (about 1 ms each) before the power-save screen comes up.
; 7530H = 30000, so about thirty seconds. Lower it to demonstrate power save
; more quickly; the two halves are compared separately, so change both.
IDLE_LIMIT_H   EQU 075H
IDLE_LIMIT_L   EQU 030H

; Main-loop passes between automatic scroll steps.
SCROLL_TICK    EQU 250

; How long the start-up banner is held, in half-seconds. 8 = 4 seconds, which
; is what the user manual says.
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
                LJMP SER_ISR               ; a byte from the Topic 1 board

;===============================================================================
; MAIN
;===============================================================================
                ORG 0030H
MAIN:           MOV SP,#STACK_TOP
                LCALL PORT_INIT
                LCALL SER_INIT
                SETB LED_POWER             ; blue: powered and listening
; Hold the partner board before anything else. If the two are switched on
; together it is now waiting rather than sending into a board that is still
; running its banner - and, more importantly, the password digits about to be
; typed on its keypad will be forwarded rather than counted there as a number.
                LCALL LINK_HOLD
                MOV PEND_BYTE,#0
; MANUAL from the start, as the manual says. * and D are still free to be CLR
; and Ans on the answer screen, because the partner board only turns them into
; scroll keys when the answer it sent was actually too long for one row.
                MOV SCR_MODE,#SCR_MANUAL
                MOV RX_STATE,#ST_IDLE
                MOV SAVE_STATE,#ST_EQ
                MOV EQ_LEN,#0
                MOV OUT_LEN,#0
                MOV TITLE_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV TICK,#0
                CLR F_ERR
                CLR F_NOTE
                CLR F_MENU
                CLR F_LIT
                CLR F_P2
; TWO ROWS FROM THE START: the equation on line 1 and the answer on line 2,
; every time. One row is a choice made in the C menu, not the thing you are
; given. The partner board starts with its own copy of this clear, so neither
; has to tell the other at power-up.
                CLR F_1ROW
                LCALL LCD_INIT
                LCALL LCD_CGRAM            ; load the eight custom characters

; Say who we are BEFORE asking for anything. The lock screen coming up the
; instant the board powers on gives no sign that it started correctly, and no
; sign of whose board it is. This runs after LCD_CGRAM because the banner uses
; two of the custom characters.
                LCALL SPLASH

; Warm reset or cold power-up? On a cold start the password bytes are rubbish
; and have to be replaced by the built-in default.
                LCALL PW_TEST
                JC MAIN_WARM
                MOV A,#PW_DEFAULT
                LCALL PW_SAVE

; A lockout that was still running when RESET was pressed is finished first, so
; the reset button cannot be used to skip the cooling-off period.
MAIN_WARM:      MOV A,PW_STATE
                ANL A,#00FH
                JZ MAIN_ASK
                LCALL PW_SERVE

MAIN_ASK:       MOV A,PW_STATE
                JNB ACC.7,MAIN_OPEN        ; password switched off: go straight in
                LCALL PW_LOCK              ; must unlock before the board runs

; Ready. The entry screen the user manual draws - an empty line 1 with the
; cursor on it, and "Enter number" underneath - and then the partner board is
; told it may start.
MAIN_OPEN:      CLR F_SLEEP
                MOV IDLE_LO,#0
                MOV IDLE_HI,#0
                MOV RX_STATE,#ST_EQ
                MOV EQ_LEN,#0
                CLR F_P2
                LCALL REDRAW
                LCALL LINK_CLEAR           ; not LINK_RUN: nothing typed before
                                           ; this point belongs to the user

;===============================================================================
; MAIN LOOP
;-------------------------------------------------------------------------------
; Read a byte if one is waiting, otherwise let about a millisecond pass and use
; it to drive the two timers - the automatic scroll step and the idle carousel.
; Nothing here blocks, so a byte arriving during a scroll is still collected by
; the interrupt and handled on the next pass.
;===============================================================================
MAIN_LOOP:      LCALL GET_BYTE
                JC ML_DISPATCH
                MOV R5,#1
                LCALL DELAY_MS             ; about 1 ms per pass
                LCALL TICK_SCROLL
                LCALL TICK_IDLE
                SJMP MAIN_LOOP

; A byte arrived, so the board is not idle any more.
ML_DISPATCH:    MOV IDLE_LO,#0
                MOV IDLE_HI,#0

; Waking from power save. The manual is explicit that the first key only wakes
; the display and is NOT treated as input, so that you cannot start a
; calculation by accident while bringing the board back. The byte is dropped
; here, and - like a phone - the password is asked for again if one is set.
                JNB F_SLEEP,ML_AWAKE
                CLR F_SLEEP
                MOV A,PW_STATE
                JNB ACC.7,ML_WAKE_DRAW     ; password off: just come back
                LCALL PW_LOCK
ML_WAKE_DRAW:   LCALL REDRAW               ; your expression is where you left it
                LCALL LINK_RUN             ; and the keypad is theirs again
                LJMP MAIN_LOOP

ML_AWAKE:       MOV TMPA,A                 ; keep it; the tests below destroy A

; A byte that followed RX_LIT is TEXT whatever its value, so it must be taken
; out of the stream before any command is looked for. This is the one thing that
; lets the CGRAM square root and superscript two - codes 008H and 009H, which
; would otherwise read as "rub out" and nothing at all - appear in an equation.
                JNB F_LIT,ML_D1
                CLR F_LIT
                LJMP RX_PRINT
ML_D1:          CJNE A,#RX_LIT,ML_D1A
                SETB F_LIT
                LJMP MAIN_LOOP

ML_D1A:         CJNE A,#RX_START,ML_D2
                LJMP RX_NEWEQ
ML_D2:          CJNE A,#RX_RESULT,ML_D2N
                LJMP RX_ANSBEGIN
ML_D2N:         CJNE A,#RX_NOTE1,ML_D2M
                CLR F_MENU                 ; a confirmation: line 2 only
                LJMP RX_NOTEBEGIN
ML_D2M:         CJNE A,#RX_MENU1,ML_D2S
                LJMP RX_MENUBEGIN          ; a menu: it owns both lines
ML_D2S:         CJNE A,#RX_MSEP,ML_D3
                LJMP RX_MENULIST
ML_D3:          CJNE A,#RX_END,ML_D3N
                LJMP RX_ANSEND
ML_D3N:         CJNE A,#RX_NOTE2,ML_D4
                LJMP RX_NOTEEND
ML_D4:          CJNE A,#RX_BACK,ML_D5
                LJMP RX_RUBOUT
ML_D5:          CJNE A,#RX_CLEAR,ML_D6
                LJMP RX_CLEARALL
ML_D6:          CJNE A,#RX_SCRL,ML_D7
                LJMP RX_LEFT
ML_D7:          CJNE A,#RX_SCRR,ML_D8
                LJMP RX_RIGHT
ML_D8:          CJNE A,#RX_MANUAL,ML_D9
                MOV SCR_MODE,#SCR_MANUAL
                LJMP MAIN_LOOP             ; the Topic 1 board shows the message
ML_D9:          CJNE A,#RX_AUTO,ML_D9A
                MOV SCR_MODE,#SCR_AUTO
                LJMP MAIN_LOOP

; 013H / 014H - C A on the partner board: how a finished sum is laid out. Only
; the flag is set here; the layout is applied by RX_ANSEND when the next result
; arrives, which is where the decision has always been taken.
ML_D9A:         CJNE A,#RX_ROWS1,ML_D9B
                SETB F_1ROW
                LJMP MAIN_LOOP
ML_D9B:         CJNE A,#RX_ROWS2,ML_D9C
                CLR F_1ROW
                LJMP MAIN_LOOP

; 01DH / 01EH - the orange LED, during the partner board's password lockout.
; Nothing else is touched: the countdown text arrives as an ordinary note and
; whatever was on line 1 stays there.
ML_D9C:         CJNE A,#RX_WAITON,ML_D9D
                SETB LED_WAIT
                LJMP MAIN_LOOP
ML_D9D:         CJNE A,#RX_WAITOFF,ML_D9E
                CLR LED_WAIT
                LJMP MAIN_LOOP

; 016H / 01FH - the two LEDs of the partner board's password screen. Red is the
; same single blink any other error gets; green is the one the unlock used to
; blink here, back when this board owned the lock.
ML_D9E:         CJNE A,#RX_BADPW,ML_D9F
                LCALL ERROR_SIGNAL
                LJMP MAIN_LOOP
ML_D9F:         CJNE A,#RX_OKLED,ML_D10
                SETB LED_OK
                LCALL SUCCESS_SIGNAL
                LJMP MAIN_LOOP

; C 6 - lock now. The manual says locking also clears your working, because
; locking deliberately is a different intention from the board going to sleep.
ML_D10:         CJNE A,#RX_LOCK,ML_D11
                MOV A,PW_STATE
                JNB ACC.7,ML_D10_OFF       ; no password set, nothing to lock with
                LCALL PW_LOCK
                LCALL LINK_CLEAR           ; locking clears the working, so the
                LJMP RX_CLEARALL           ; partner board must clear too
ML_D10_OFF:     MOV DPTR,#MSG_PWDIS
                LJMP RX_NOTE

; C 8 - password on / off. This board owns the setting, so it also owns the
; message that confirms it.
ML_D11:         CJNE A,#RX_PWTOG,ML_D12
                LCALL PW_TOGGLE            ; returns DPTR = the message
                LJMP RX_NOTE

; C 9 and C 0 - one-line and two-line mode, Topic 2 basic functions 1 and 2.
;
; A SETTING, so it is applied the way every other setting is: set it, show it,
; and carry straight on. There is no REDRAW here because the confirmation string
; IS the screen until the next key arrives, and no SUCCESS_SIGNAL because green
; is the ANSWER signature - a second of it after a menu choice was both a wrong
; use of the LED and most of the delay being complained about.
ML_D12:         CJNE A,#RX_LINE1,ML_D13
                LCALL STRING_ONE
                LJMP MAIN_LOOP
ML_D13:         CJNE A,#RX_LINE2,ML_D14
                LCALL STRING_TWO
                LJMP MAIN_LOOP

; The prank. The Topic 1 board decides when this fires - only it knows whether
; there was really a calculation to do - and sends this byte in place of the
; answer it would otherwise have sent.
; THE ORANGE LED MUST GO OUT HERE, and it did not.
;
; Orange means "the '=' has gone across and the answer is being worked out". It
; is lit by RX_P_ADD the moment that '=' arrives and put out by RX_ANSEND when
; the result lands - but a prank never produces a result. This byte arrives
; INSTEAD of one, RX_ANSEND is never reached, and orange was left burning right
; through the joke and for as long afterwards as the next equation took to
; start. The one LED that means "still waiting" was lit when nothing was coming.
;
; Red blinks instead, exactly as it would for a real error. The prank is meant
; to look like the calculator has fallen over, and this is the part of that the
; LEDs are responsible for: no "working on it" light, one "that went wrong"
; blink, then the joke. Nothing is arriving while it runs - the partner board
; sends this byte in place of the answer and then waits for a key.
ML_D14:         CJNE A,#RX_JOKE,ML_D15
                CLR LED_WAIT               ; no answer is coming; stop saying one is
                LCALL JOKE_DEMO            ; the red blink is inside it, over the
                                           ; fake error rather than over line 2
                LCALL REDRAW
                LJMP MAIN_LOOP

; 012H - the partner board has closed a menu, so both lines go back to what they
; were showing before it opened.
ML_D15:         CJNE A,#RX_MCLOSE,ML_D16
                LJMP RX_MCLOSED

; 01BH / 01CH - which prompt belongs on line 2. Only the partner board knows
; whether an operator is waiting for its second number, so it says so as the
; operator goes onto the line and again when CLR takes it off.
ML_D16:         CJNE A,#RX_P1,ML_D17
                CLR F_P2
                LCALL SHOW_PROMPT
                LJMP MAIN_LOOP
ML_D17:         CJNE A,#RX_P2,ML_PRINT
                SETB F_P2
                LCALL SHOW_PROMPT
                LJMP MAIN_LOOP

; Anything printable - 20H to 7EH - is text. Everything else is a control byte
; this board does not use, and is dropped without comment.
ML_PRINT:       MOV A,TMPA
                CLR C
                SUBB A,#020H
                JC ML_IGNORE               ; below a space: a control byte
                MOV A,TMPA
                CLR C
                SUBB A,#07FH
                JNC ML_IGNORE              ; 7FH and above
                LJMP RX_PRINT
ML_IGNORE:      LJMP MAIN_LOOP

;===============================================================================
; PROTOCOL HANDLERS
;===============================================================================
; 002H - the partner board has started a new equation.
RX_NEWEQ:       MOV EQ_LEN,#0
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV RX_STATE,#ST_EQ
                CLR F_ERR
                CLR F_NOTE
                CLR F_MENU
                CLR F_P2                   ; a fresh line wants the first number
                CLR LED_OK
                CLR LED_ERROR
                CLR LED_WAIT
                MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                LCALL SHOW_EQUATION
                LCALL SHOW_PROMPT
                LJMP MAIN_LOOP

; A printable character. Where it goes depends on what is being received.
RX_PRINT:       MOV A,RX_STATE
                CJNE A,#ST_TITLE,RX_P_ANS
                MOV A,TMPA                 ; part of a menu title
                LCALL TITLE_CHAR
                LJMP MAIN_LOOP
RX_P_ANS:       MOV A,RX_STATE
                CJNE A,#ST_ANS,RX_P_EQ
                MOV A,TMPA                 ; part of a result, note or menu list
                LCALL OUT_CHAR
                LJMP MAIN_LOOP

; Part of the equation. ST_IDLE and ST_DONE both mean "the last thing is
; finished", so a character arriving now starts a fresh equation - including the
; case where the partner board never sent its 002H at all.
RX_P_EQ:        MOV A,RX_STATE
                CJNE A,#ST_EQ,RX_P_NEW
                SJMP RX_P_ADD
RX_P_NEW:       MOV A,RX_STATE
                CJNE A,#ST_WAIT,RX_P_FRESH
                SJMP RX_P_ADD              ; still the same line, after the '='
RX_P_FRESH:     MOV EQ_LEN,#0
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                CLR F_ERR
                CLR F_NOTE
                CLR F_MENU
                CLR F_P2
                CLR LED_OK
                CLR LED_ERROR
                MOV RX_STATE,#ST_EQ
                MOV A,#CMD_CLEAR
                LCALL LCD_WCMD

RX_P_ADD:       MOV A,TMPA
                LCALL EQ_APPEND
                JC RX_P_FULL
                LCALL SHOW_EQUATION
; An '=' means the partner board is about to work the answer out. Say so, and
; light the orange LED - the only visible sign that the two boards are talking
; while the other one is busy.
                MOV A,TMPA
                CJNE A,#'=',RX_P_DONE
                MOV RX_STATE,#ST_WAIT
                SETB LED_WAIT
; In one-line mode the orange LED is the whole of "working on it". Putting
; "Computing..." on line 2 would switch the bottom row on for the fraction of a
; second the sum takes and off again as the answer landed, which reads as a
; flicker rather than as information.
                JB F_1ROW,RX_P_DONE
                MOV DPTR,#MSG_WAIT
                LCALL SHOW_LINE2
RX_P_DONE:      LJMP MAIN_LOOP
RX_P_FULL:      MOV DPTR,#MSG_LONG         ; 20 characters is all the buffer holds
                LCALL SHOW_LINE2
                LJMP MAIN_LOOP

; 008H - rub out the last equation character.
RX_RUBOUT:      MOV A,RX_STATE
                CJNE A,#ST_EQ,RX_RB_END
                MOV A,EQ_LEN
                JZ RX_RB_END
                DEC EQ_LEN
                LCALL SHOW_EQUATION
RX_RB_END:      LJMP MAIN_LOOP

; 003H - the result starts here.
RX_ANSBEGIN:    CLR F_NOTE
                CLR F_MENU
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV RX_STATE,#ST_ANS
                LJMP MAIN_LOOP

; 005H - a plain note: one line of text for line 2 only. The partner board's
; menu confirmations arrive this way - "Scroll: AUTO", "Binary: ON", "Cleared" -
; and the manual is explicit that your expression stays on line 1 untouched
; while one is showing. Whatever the board was doing is parked so it can be put
; straight back when the note ends.
RX_NOTEBEGIN:   SETB F_NOTE
                LCALL SAVE_RXSTATE
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV RX_STATE,#ST_ANS
                LJMP MAIN_LOOP

; 004H - a menu. The title is collected into its own buffer rather than into
; EQ_BUF, because a menu can be opened half way through typing and the equation
; has to survive it.
RX_MENUBEGIN:   SETB F_NOTE
                SETB F_MENU
                LCALL SAVE_RXSTATE
                MOV TITLE_LEN,#0
                MOV RX_STATE,#ST_TITLE
                LJMP MAIN_LOOP

; 00BH - the title has ended; the option list follows and goes to line 2.
RX_MENULIST:    MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV RX_STATE,#ST_ANS
                LJMP MAIN_LOOP

; 006H - the end of a note or of a menu.
RX_NOTEEND:     LCALL CALC_SCRMAX
                MOV VIEW_POS,#0
                MOV TICK,#0
                JB F_MENU,RNE_MENU
                LCALL RENDER_OUT           ; line 2 only; line 1 is untouched
                MOV RX_STATE,SAVE_STATE
                CLR F_NOTE
; GREEN CONFIRMS A C-MENU CHOICE, not just a finished calculation.
;
; Every option on the C menu answers with one of these notes - "Scroll: AUTO",
; "Base: BINARY", "Answer: 2 ROWS", "Password: ON" - and green is the board's
; "that worked" light, so it belongs here as much as it belongs on an answer.
; Without it the only sign a menu key had done anything was one line of text
; that looks much like the line before it.
;
; Blocking for the second SUCCESS_SIGNAL takes is safe on this path: the note is
; the LAST thing the partner board sends before it goes back to waiting for a
; key, so nothing is arriving while this runs.
                SETB LED_OK
                LCALL SUCCESS_SIGNAL
                LJMP MAIN_LOOP
; A menu owns both rows: the title on line 1, the option list scrolling on
; line 2. ST_MENU is what lets TICK_SCROLL walk that list along in AUTO mode,
; and the list is the best thing on either board for showing scrolling off,
; because it can never fit however the settings are left.
RNE_MENU:       LCALL SHOW_TITLE
                LCALL RENDER_OUT
                MOV RX_STATE,#ST_MENU
                LJMP MAIN_LOOP

; 012H - the menu has been closed. Line 1 goes back to the equation and line 2
; to the prompt or the finished sum, exactly as the manual says: "your
; expression is still on line 1, untouched". The option list was living in
; OUT_BUF, so a result that had been on line 2 is gone with it - a short sum is
; merged onto line 1 anyway, and line 1 is all the manual promises back.
RX_MCLOSED:     MOV A,RX_STATE
                CJNE A,#ST_MENU,RXM_END
                LCALL MENU_ABANDON
                LCALL REDRAW
RXM_END:        LJMP MAIN_LOOP

; Put the board back the way it was before a menu opened. Used both by the close
; byte above and by the power-save path, which is how "a menu left idle is
; abandoned and nothing you were part-way through is applied" happens. The
; timeout itself is counted on the partner board now - about 30 seconds on its
; timer 0 - and reaches this board as the ordinary clear byte, so there is only
; ever ONE idle timer in the pair. See TICK_IDLE for why.
MENU_ABANDON:   MOV A,RX_STATE
                CJNE A,#ST_MENU,MA_TITLE
                SJMP MA_DO
MA_TITLE:       CJNE A,#ST_TITLE,MA_END
MA_DO:          MOV RX_STATE,SAVE_STATE
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                CLR F_NOTE
                CLR F_MENU
MA_END:         RET

; Park the state a note or a menu is interrupting - but only the first time, so
; that the title, the separator and the end byte of one menu cannot each
; overwrite it with a state belonging to the menu itself.
SAVE_RXSTATE:   MOV A,RX_STATE
                CJNE A,#ST_ANS,SRS_1
                RET
SRS_1:          CJNE A,#ST_TITLE,SRS_2
                RET
SRS_2:          CJNE A,#ST_MENU,SRS_3
                RET
SRS_3:          MOV SAVE_STATE,A
                RET

; 00DH - the result is complete.
;
; TWO ROWS BY DEFAULT: the equation stays on line 1 and the answer has the whole
; of line 2 to itself. That layout always works - nothing is ever squeezed, and
; a long answer scrolls in a row of its own rather than dragging the equation
; off the screen with it.
;
; The one-row form - "12+34= 46" as a single statement, with line 2 left blank -
; is what C A asks for. It is still only a REQUEST: if the equation and the
; answer together will not fit on one row, this falls back to two anyway, which
; is what EQ_APPEND_ANS reports with its carry.
;
; An error message always takes the two-row layout whatever the mode says.
; "ERR DIVIDE BY 0" is fifteen characters on its own and would push the equation
; off the screen.
; Notes and menus no longer come through here - they have their own end handler
; at RX_NOTEEND - so this is the result path and nothing else.
RX_ANSEND:      MOV RX_STATE,#ST_DONE
                CLR LED_WAIT
                MOV TICK,#0
                MOV VIEW_POS,#0
                CLR F_ERR
                CLR F_P2                   ; the sum is over; no operand is due
                LCALL IS_ERROR
                JNC RX_A_OK
                SETB F_ERR
                SJMP RX_A_TWO
RX_A_OK:        JNB F_1ROW,RX_A_TWO        ; two rows unless C 9 asked for one
                LCALL EQ_APPEND_ANS
                JC RX_A_TWO                ; too long for one row: use both
                MOV OUT_LEN,#0             ; line 1 has it all, so line 2 is bare
                LCALL CALC_SCRMAX
                LCALL LCD_ONE              ; and the bottom row is switched OFF
                LCALL SHOW_EQ_FINAL        ; rather than left blank
                SJMP RX_A_LED
RX_A_TWO:       LCALL CALC_SCRMAX
                LCALL SHOW_EQ_FINAL        ; finished: no cursor after it
                LCALL RENDER_OUT           ; which turns the bottom row back on
RX_A_LED:       JB F_ERR,RX_A_BAD
                SETB LED_OK
                LCALL SUCCESS_SIGNAL
                LJMP MAIN_LOOP
RX_A_BAD:       LCALL ERROR_SIGNAL
                LJMP MAIN_LOOP

; Put " <result>" on the end of the equation. Carry = 0 when the whole thing
; fitted on line 1, carry = 1 when it did not and line 2 must carry it instead.
;
; All or nothing. Copying until the buffer filled would leave a TRUNCATED number
; on line 1 - "= 4" where the answer was 46 - which is worse than not showing it
; there at all. So the total is measured first, and if it will not fit the
; equation is left exactly as it was.
;
; What it has to fit inside is EQ_WIN, the 15 columns line 1 can SHOW, and not
; EQ_MAX, the 20 bytes the buffer can hold. Anything longer than the window is
; drawn from its tail and the left edge scrolls off with nothing to bring it
; back. Being the smaller of the two limits, EQ_WIN also keeps every append
; safely inside the buffer, so EQ_APPEND below cannot fail.
EQ_APPEND_ANS:  MOV A,OUT_LEN
                JZ EAA_NOFIT               ; nothing arrived, nothing to add
                MOV A,EQ_LEN
                ADD A,OUT_LEN
                INC A                      ; the space between '=' and the answer
                CLR C
                SUBB A,#EQ_WIN
                JC EAA_FITS                ; total is inside the window
                JNZ EAA_NOFIT              ; total is past it
EAA_FITS:       MOV A,#' '                 ; "= 46", never "=46"
                LCALL EQ_APPEND
                MOV R3,OUT_LEN
                MOV R1,#OUT_BUF
EAA_COPY:       MOV A,@R1
                LCALL EQ_APPEND            ; uses R0 and TMPB, leaves R1 and R3
                INC R1
                DJNZ R3,EAA_COPY
                CLR C
                RET
EAA_NOFIT:      SETB C
                RET

; 00CH - clear everything and go back to the idle screen.
RX_CLEARALL:    MOV EQ_LEN,#0
                MOV OUT_LEN,#0
                MOV VIEW_POS,#0
                MOV SCR_MAX,#0
                MOV RX_STATE,#ST_IDLE
                CLR F_ERR
                CLR F_NOTE
                CLR LED_OK
                CLR LED_ERROR
                CLR LED_WAIT
                LCALL IDLE_SCREEN
                LJMP MAIN_LOOP

; 00EH / 00FH - manual scrolling, driven by the partner board's * and D keys.
; Both wrap round, so every part of a long result stays reachable from either
; direction. They work whatever the scroll mode is: a nudge by hand during an
; automatic scroll is a reasonable thing to want.
RX_LEFT:        MOV A,SCR_MAX
                JZ RX_S_END                ; it all fits; there is nowhere to go
                MOV A,VIEW_POS
                JZ RX_L_WRAP
                DEC VIEW_POS
                SJMP RX_S_SHOW
RX_L_WRAP:      MOV VIEW_POS,SCR_MAX
                SJMP RX_S_SHOW
RX_RIGHT:       MOV A,SCR_MAX
                JZ RX_S_END
                MOV A,VIEW_POS
                CJNE A,SCR_MAX,RX_R_INC
                MOV VIEW_POS,#0
                SJMP RX_S_SHOW
RX_R_INC:       INC VIEW_POS
RX_S_SHOW:      LCALL RENDER_OUT
RX_S_END:       LJMP MAIN_LOOP

; A one-off note on line 2 that the next screen redraw will replace.
RX_NOTE:        LCALL SHOW_LINE2
                LJMP MAIN_LOOP

;===============================================================================
; PASSWORD LOCK
;-------------------------------------------------------------------------------
; The board will not display anything until the four-digit password (1234) is
; entered, unless the password has been switched off from the menu. The digits
; are typed on the PARTNER board's keypad and arrive here as ordinary ASCII, the
; same way equation characters do - this board has no keys of its own, but it
; does not need any.
;
; Three wrong tries lock it for PW_LOCK_SECS seconds, counting down on screen
; with the ORANGE LED blinking once per second. That countdown lives in
; PW_STATE, which survives a reset, so pressing RESET cannot skip it.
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

; Menu option 5: switch the start-up password on or off. Returns DPTR pointing
; at the message to show. Like every other setting here it survives the reset
; button but not a power cut, because it lives in RAM; change PW_DEFAULT to move
; the power-up default itself.
PW_TOGGLE:      MOV A,PW_STATE
                XRL A,#PW_BIT_ON
                LCALL PW_SAVE
                MOV DPTR,#MSG_PWOFF
                JNB ACC.7,PW_TOG_END
                MOV DPTR,#MSG_PWON
PW_TOG_END:     RET

; The partner board is held for as long as the lock screen is up, so the digits
; typed on its keypad arrive here as a password and are not also counted there
; as a number being typed. The matching LINK_RUN is sent by whoever called this,
; once the screen belongs to the calculator again.
PW_LOCK:        LCALL LINK_HOLD
                MOV PW_TRIES,#0
PW_ASK:         MOV CNT1,#0                ; no digits entered yet
; THROW AWAY ANYTHING ALREADY IN THE RING BEFORE THE FIELD IS DRAWN.
;
; This is what made the password behave as if it had a mind of its own. The ring
; buffer keeps collecting the whole time, and at power-up the partner board's
; own reset puts a transition on the line that the receiver reads as a byte. Any
; such byte sitting in the ring when this screen opened was taken as a password
; digit before the user had touched the keypad, so the field was already one,
; two or three digits deep: pressing a single key could complete a four-digit
; entry and report WRONG PASSWORD, and a correct 1234 typed after that landed in
; the buffer shifted by one and failed as well. It only came right on a later
; attempt, once the stray byte had been used up.
;
; The password field must count key presses made AFTER it appears, and nothing
; else, so the ring is emptied here - on the first ask and on every retry.
                MOV SER_TAIL,SER_HEAD      ; one instruction: the ISR cannot
                MOV PEND_BYTE,#0           ; interleave with it
                MOV DPTR,#MSG_PW1
                LCALL SHOW_LINE1
                LCALL PW_SHOW
PW_KEY:         LCALL PW_GETKEY
                CJNE A,#RX_BACK,PW_DIGIT
                MOV A,CNT1                 ; their CLR key rubs out one digit
                JZ PW_KEY
                DEC CNT1
                LCALL PW_SHOW
                SJMP PW_KEY
PW_DIGIT:       CLR C                      ; ignore anything that is not 0..9
                SUBB A,#'0'
                JC PW_KEY
                MOV TMPA,A
                CLR C
                SUBB A,#10
                JNC PW_KEY
                MOV A,CNT1
                CJNE A,#4,PW_STORE         ; already four digits: ignore
                SJMP PW_KEY
PW_STORE:       ADD A,#PW_BUF
                MOV R0,A
                MOV A,TMPA
                MOV @R0,A
                INC CNT1
                LCALL PW_SHOW
                MOV A,CNT1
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
; Right. Tell the partner board to throw its line away BEFORE the welcome
; blinking, and MAIN_OPEN / ML_D10 tell it again about a second later. Two
; copies, seconds apart, and either one on its own is enough.
PW_OK:          LCALL LINK_CLEAR
                CLR LED_ERROR              ; drop the red left on by a bad try
                MOV DPTR,#MSG_PWOK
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
                RET

; Wait for one byte on the lock screen. Blocking on purpose - nothing else on
; this board may run until the password is right, so there is no idle timer and
; no carousel here.
; SAY "HOLD" AGAIN, ABOUT TWICE A SECOND, FOR AS LONG AS THIS SCREEN IS UP.
;
; One announcement at power-up is not enough. Both boards come out of reset at
; the same moment, and if this one gets its LINK_HOLD onto the wire before the
; partner board has finished SER_INIT the byte lands on a receiver that is not
; listening yet and is gone. The partner then treats the four password digits as
; a number being typed, and the first sum of the session reads 12341+1= 12342
; instead of 1+1= 2 - the password with the first real keypress stuck on the end.
;
; Repeating costs one byte every half second on a wire that is otherwise silent,
; and it closes the window whatever caused it: a lost byte, a slow reset, one
; board switched on before the other, or the partner board being reset on its
; own while this screen is up.
PW_GETKEY:      MOV R2,#0
                MOV R3,#0
PWG_LOOP:       LCALL GET_BYTE
                JC PWG_DONE
                DJNZ R2,PWG_LOOP
                DJNZ R3,PWG_LOOP
                LCALL LINK_HOLD
                SJMP PW_GETKEY
PWG_DONE:       RET

; Show the four-character field: '*' for each digit entered, '_' for the rest,
; so you can see how many have gone in without showing them.
PW_SHOW:        LCALL LCD_TWO              ; the field lives on the bottom row
                MOV A,#LINE2
                LCALL LCD_WCMD
                MOV R2,#4
                MOV R3,#0
PWS_LOOP:       MOV A,R3
                CLR C
                SUBB A,CNT1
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

; Compare the four entered digits with PW_CODE. Carry = 1 means they match.
PW_CHECK:       MOV R2,#0
PW_CMP:         MOV DPTR,#PW_CODE
                MOV A,R2
                MOVC A,@A+DPTR             ; the expected character, e.g. '1'
                CLR C
                SUBB A,#'0'                ; turn it into the value 1
                MOV TMPB,A
                MOV A,R2
                ADD A,#PW_BUF
                MOV R0,A
                MOV A,@R0                  ; the digit that was entered
                CJNE A,TMPB,PW_FAIL
                INC R2
                MOV A,R2
                CJNE A,#4,PW_CMP
                SETB C                     ; all four matched
                RET
PW_FAIL:        CLR C
                RET

; Cooling-off period after three wrong tries: a countdown on line 2 with the
; ORANGE LED blinking. The seconds still to serve live in the low nibble of
; PW_STATE, which survives a reset, so pressing RESET during the countdown does
; not skip it - MAIN sees the part-served lockout and calls PW_SERVE to finish.
PW_LOCKOUT:     MOV A,PW_STATE             ; load the counter with the full time
                ANL A,#0F0H
                ORL A,#PW_LOCK_SECS
                LCALL PW_SAVE

; The ORANGE LED marks the cooling-off period. Red is left alone so it keeps
; meaning "you got it wrong" - during the lockout nothing is going wrong, you
; are simply being made to wait.
;
; It BLINKS rather than sitting on, and the blink is not decorative: the loop
; already spends one second per count as two DELAY_500MS calls, so lighting the
; LED across the first and clearing it across the second gives exactly ONE FLASH
; PER SECOND REMAINING. Count the flashes and you know the wait without reading
; the screen. No timer and no extra delay - just where those two lines sit.
PW_SERVE:       MOV DPTR,#MSG_PWLOCK
                LCALL SHOW_LINE1
PWL_SEC:        LCALL LCD_TWO
                MOV A,#LINE2
                LCALL LCD_WCMD
                MOV DPTR,#MSG_PWWAIT
                MOV R3,#5                  ; characters written so far: 'Wait '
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
                INC R3
PWL_ONES:       MOV A,B
                ADD A,#'0'
                LCALL LCD_WDATA
                MOV A,#'s'
                LCALL LCD_WDATA
                MOV A,#14                  ; 16 columns, less the digit and 's'
                CLR C
                SUBB A,R3
                MOV R4,A
                LCALL LCD_SPACES
                SETB LED_WAIT              ; one flash per second still to serve
                LCALL DELAY_500MS
                CLR  LED_WAIT
                LCALL DELAY_500MS
                MOV A,PW_STATE             ; one more second served
                DEC A                      ; the counter is never 0 here, so this
                LCALL PW_SAVE              ; cannot borrow into the enable bit
                ANL A,#00FH
                JNZ PWL_SEC
                CLR  LED_WAIT              ; already off, but do not rely on it
                RET

;===============================================================================
; TIMERS
;===============================================================================
; Step the automatic scroll. Only a finished result scrolls, and only when it is
; too long for the screen and the mode asks for it.
; A menu list scrolls under exactly the same rule as a result, so the two share
; this routine, the window, VIEW_POS and SCR_MAX. The menu is the easy one to
; watch, because it never fits; the answer is the one that shows why the feature
; has to exist at all.
TICK_SCROLL:    MOV A,RX_STATE
                CJNE A,#ST_DONE,TS_MENU
                SJMP TS_MODE
TS_MENU:        MOV A,RX_STATE
                CJNE A,#ST_MENU,TS_END
TS_MODE:        MOV A,SCR_MODE
                CJNE A,#SCR_AUTO,TS_END
                MOV A,SCR_MAX
                JZ TS_END                  ; the whole result already fits
                INC TICK
                MOV A,TICK
                CJNE A,#SCROLL_TICK,TS_END
                MOV TICK,#0
                MOV A,VIEW_POS
                CJNE A,SCR_MAX,TS_STEP
                MOV VIEW_POS,#0            ; reached the end, start again
                SJMP TS_DRAW
TS_STEP:        INC VIEW_POS
TS_DRAW:        LCALL RENDER_OUT
TS_END:         RET

; POWER SAVE. Thirty seconds with nothing arriving and the screen goes back to
; the home face - the same two lines shown at start-up, so the board has one
; face you recognise, the way a phone does. The next byte only wakes it (see
; ML_DISPATCH) and is not treated as input.
;
; Unlike the entry screen this does not care what state the board is in: an
; equation half typed, an answer on show, a menu open or nothing at all, thirty
; seconds idle gets you here and your work is still underneath when you return.
; POWER SAVE IS TIMED ON THE PARTNER BOARD NOW, so this counter is switched off
; and the routine returns immediately. Everything below still works and is left
; for reference; delete the RET to hand the timing back to this board.
;
; Only one board may own the timeout, and it has to be the one with the keypad.
; The key that wakes the screen must not also be typed, and the password has to
; be asked for - neither is possible from here, because this board has no keys.
; With both timers running, whichever expired first won: this one usually did,
; woke itself on the next byte and redrew, and pressing 1 on the home screen
; printed a 1 instead of asking for the password.
;
; The partner board now counts about 30 seconds on its timer 0 and sends 00CH,
; which RX_CLEARALL turns into the home screen. One timer, one owner, and the
; two can no longer disagree.
TICK_IDLE:      RET

                JB F_SLEEP,TI_END          ; already asleep, nothing to count
                MOV A,IDLE_LO
                ADD A,#1
                MOV IDLE_LO,A
                MOV A,IDLE_HI
                ADDC A,#0
                MOV IDLE_HI,A
                CJNE A,#IDLE_LIMIT_H,TI_END
                MOV A,IDLE_LO
                CJNE A,#IDLE_LIMIT_L,TI_END
                MOV IDLE_LO,#0
                MOV IDLE_HI,#0
                SETB F_SLEEP
; An open menu is abandoned rather than left underneath the home screen: nothing
; you were part-way through choosing is applied, and the equation below it is
; untouched. Then the partner board is
; told to hold, so the key that wakes this screen is not ALSO taken there as
; input - the manual is explicit that the first key only wakes the display.
                LCALL MENU_ABANDON
                LCALL LINK_HOLD
                LCALL IDLE_SCREEN
TI_END:         RET

;===============================================================================
; SERIAL LINK
;===============================================================================
; Set up the UART and empty the ring buffer. Timer 1 free-runs from here on and
; is not used for anything else, so nothing ever has to stop it.
SER_INIT:       MOV TMOD,#SER_TMOD
                MOV TH1,#SER_RELOAD
                MOV TL1,#SER_RELOAD
                SETB TR1
                MOV SCON,#SER_SCON
                MOV SER_HEAD,#0            ; head = tail = 0, an empty ring
                MOV SER_TAIL,#0
                SETB ES
                SETB EA
                RET

; One byte has arrived. Put it in the ring and get out; what it MEANS is decided
; in the main loop, where there is time. ACC, PSW and R0 are saved, so the
; interrupted code cannot tell this ran.
;
; It now has a second job. This board transmits as well, so TI can raise the
; same interrupt - and a TI left standing would re-enter the ISR for ever. It is
; cleared here and reported to BACK_PUT through F_TXDONE, which is why the back
; wire needs no polling loop of its own and never has to disable ES. Both flags
; are tested on every entry, because one interrupt can be either or both.
SER_ISR:        PUSH ACC
                PUSH PSW
                PUSH 000H                  ; R0, by its direct address
                JNB TI,SI_RX
                CLR TI
                SETB F_TXDONE              ; the byte on the back wire has gone
SI_RX:          JNB RI,SER_OUT             ; nothing to collect
                CLR RI
                MOV A,SER_HEAD
                INC A
                ANL A,#SER_MASK            ; A = the slot after this one
                CJNE A,SER_TAIL,SER_ROOM
                SJMP SER_OUT               ; caught the tail: ring full, drop it
SER_ROOM:       PUSH ACC                   ; on the stack, NOT in a register -
                MOV A,SER_HEAD             ; the main program owns every one
                ADD A,#SER_RING            ; except the three saved above
                MOV R0,A
                MOV A,SBUF
                MOV @R0,A                  ; the byte itself
                POP ACC                    ; the next slot again
                MOV SER_HEAD,A             ; and only now move the head
SER_OUT:        POP 000H
                POP PSW
                POP ACC
                RETI

; Take one byte out of the ring. Carry = 1 with the byte in A, carry = 0 when
; nothing is waiting.
;
; SER_ISR only ever writes SER_HEAD and only ever reads SER_TAIL; this routine
; does the opposite. One writer each way means neither can tread on the other,
; so no interrupt has to be disabled to read the buffer.
SER_GET:        MOV A,SER_TAIL
                CJNE A,SER_HEAD,SG_HAVE
                CLR C                      ; tail has caught the head: nothing in
                RET
SG_HAVE:        ADD A,#SER_RING            ; A is still the tail index
                MOV R0,A
                MOV A,@R0
                MOV TMPB,A                 ; park the byte while the tail moves
                MOV A,SER_TAIL
                INC A
                ANL A,#SER_MASK
                MOV SER_TAIL,A
                MOV A,TMPB
                SETB C
                RET

; The same thing, but a byte the carousel read early is handed back first.
; PEND_BYTE is 0 when there is none, which is safe because 00H is not a byte the
; protocol ever uses.
GET_BYTE:       MOV A,PEND_BYTE
                JZ GB_SER
                MOV PEND_BYTE,#0
                SETB C
                RET
GB_SER:         LCALL SER_GET
                RET

;===============================================================================
; THE BACK WIRE
;-------------------------------------------------------------------------------
; Two bytes and no more. They tell the partner board when the screen has stopped
; belonging to the calculator - a password lock, a power save, or one of the
; screens that is dismissed by a key press - and when it belongs to it again.
;
; While a hold is in force that board forwards every key without letting it
; change anything of its own, so the four password digits reach this screen and
; nothing else. That is what keeps the two in step, and it is the only reason
; the second wire exists.
;
; Sending is not interrupt driven: it waits for F_TXDONE, which SER_ISR sets. So
; the receiver is never turned off and a byte arriving mid-transmission is still
; collected into the ring exactly as before.
;===============================================================================
BACK_PUT:       CLR F_TXDONE
                MOV SBUF,A
BP_WAIT:        JNB F_TXDONE,BP_WAIT
                RET

LINK_HOLD:      MOV A,#BK_HOLD
                LJMP BACK_PUT

LINK_RUN:       MOV A,#BK_RUN
                LJMP BACK_PUT

LINK_CLEAR:     MOV A,#BK_CLEAR
                LJMP BACK_PUT

;===============================================================================
; EQUATION BUFFER (line 1)
;===============================================================================
; Append the character in A. Carry = 1 means the buffer was full.
EQ_APPEND:      MOV TMPB,A
                MOV A,EQ_LEN
                CJNE A,#EQ_MAX,EA_ROOM
                SETB C
                RET
EA_ROOM:        ADD A,#EQ_BUF
                MOV R0,A
                MOV A,TMPB
                MOV @R0,A
                INC EQ_LEN
                CLR C
                RET

; Draw line 1: the last 15 characters of the equation plus one trailing
; character, so a long expression scrolls itself and the newest key stays
; visible. Two ways in:
;   SHOW_EQUATION  ends with '_', the cursor, because more may still be typed
;   SHOW_EQ_FINAL  ends with a space - the calculation is over, and a cursor
;                  sitting after "12 + 34 =" would suggest it is not
; The character travels in R5, which nothing in this call tree touches:
; SHOW_EQUATION itself uses R0, R1, R3 and R4, and the LCD delays use R6 and R7.
; A menu title, drawn on line 1 for as long as the menu is open and padded out
; to the full width so nothing of the equation shows past the end of it.
SHOW_TITLE:     MOV A,#LINE1
                LCALL LCD_WCMD
                MOV R0,#TITLE_BUF
                MOV A,TITLE_LEN
                MOV R2,A
                JZ SHT_PAD
SHT_LOOP:       MOV A,@R0
                LCALL LCD_WDATA
                INC R0
                DJNZ R2,SHT_LOOP
SHT_PAD:        MOV A,#LCD_COLS
                CLR C
                SUBB A,TITLE_LEN
                JZ SHT_END
                MOV R4,A
                LCALL LCD_SPACES
SHT_END:        RET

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
; RESULT BUFFER (line 2, scrollable)
;===============================================================================
; Append the character in A. Silently ignored once the buffer is full - OUT_MAX
; is 96, which is longer than any result or option list the partner board sends.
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

; The same thing for a menu title. Silently ignored past sixteen characters,
; which is the whole width of line 1 - there is nowhere for a longer one to go.
TITLE_CHAR:     MOV TMPB,A
                MOV A,TITLE_LEN
                CJNE A,#TITLE_MAX,TC_ROOM
                RET
TC_ROOM:        ADD A,#TITLE_BUF
                MOV R0,A
                MOV A,TMPB
                MOV @R0,A
                INC TITLE_LEN
                RET

; SCR_MAX is the largest window offset that still shows real text.
CALC_SCRMAX:    MOV A,OUT_LEN
                CLR C
                SUBB A,#LCD_COLS
                JNC CS_STORE
                CLR A
CS_STORE:       MOV SCR_MAX,A
                RET

; Draw the 16 characters starting at VIEW_POS on line 2, padding with spaces.
RENDER_OUT:     LCALL LCD_TWO              ; there is something to show down here
                MOV A,#LINE2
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
RO_TEXT:        MOV A,R3
                ADD A,#OUT_BUF
                MOV R0,A
                MOV A,@R0
RO_PUT:         LCALL LCD_WDATA
                INC R3
                DJNZ R2,RO_LOOP
                RET

; Carry = 1 when the result that arrived is an error message rather than a
; number. The partner board's error strings all begin "ERR", which is the whole
; test - no extra protocol byte is needed and nothing has to be agreed beyond
; the wording they already use.
IS_ERROR:       MOV A,OUT_LEN
                CLR C
                SUBB A,#3
                JC IE_NO                   ; shorter than "ERR"
                MOV R0,#OUT_BUF
                MOV A,@R0
                CJNE A,#'E',IE_NO
                INC R0
                MOV A,@R0
                CJNE A,#'R',IE_NO
                INC R0
                MOV A,@R0
                CJNE A,#'R',IE_NO
                SETB C
                RET
IE_NO:          CLR C
                RET

;===============================================================================
; SCREENS
;===============================================================================
; Start-up banner, held for SPLASH_TIME half-seconds. Deliberately the same two
; lines as the idle screen, so the board has one "home" face the way a phone
; does. Raise SPLASH_TIME if you want longer on camera during the demonstration.
SPLASH:         MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                MOV DPTR,#MSG_HOME1
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_HOME2
                LCALL SHOW_LINE2
                MOV R3,#SPLASH_TIME
SP_WAIT:        LCALL DELAY_500MS
                DJNZ R3,SP_WAIT
                RET

; The idle screen, which is also the power-up screen, so the board has one
; "home" face the way a phone does.
IDLE_SCREEN:    MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                MOV DPTR,#MSG_HOME1
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_HOME2
                LCALL SHOW_LINE2
                RET

; Put back whatever should be on screen after the carousel has been over it.
REDRAW:         MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                MOV A,RX_STATE
                CJNE A,#ST_IDLE,RD_LIVE
                LCALL IDLE_SCREEN
                RET
RD_LIVE:        MOV A,RX_STATE
                CJNE A,#ST_DONE,RD_TYPING
; MENU_SCROLL drives its option list through the same VIEW_POS and SCR_MAX the
; result scroller uses, so both have to be put back before the result is drawn
; again - otherwise SCR_MAX would still be the menu's 31 and the result would
; scroll off into blank space.
                MOV VIEW_POS,#0
                LCALL CALC_SCRMAX
; A one-line sum left OUT_LEN at 0, so there is nothing for line 2 to carry and
; turning it back on would show a blank row where the module should be dark.
                JNB F_1ROW,RD_BOTH
                MOV A,OUT_LEN
                JNZ RD_BOTH
                LCALL LCD_ONE
                LJMP SHOW_EQ_FINAL
RD_BOTH:        LCALL SHOW_EQ_FINAL        ; a finished sum: equation and result
                LCALL RENDER_OUT
                RET
RD_TYPING:      LCALL SHOW_EQUATION
                MOV A,RX_STATE
                CJNE A,#ST_WAIT,RD_INPUT
                JB F_1ROW,RD_WAIT1         ; the orange LED says it instead
                MOV DPTR,#MSG_WAIT
                LCALL SHOW_LINE2
                RET
RD_WAIT1:       LJMP LCD_ONE
RD_INPUT:       LJMP SHOW_PROMPT

; Line 2 while an equation is being typed: BLANK.
;
; It used to read "Enter number", and "Enter 2nd value" once an operator was on
; the line. That was wrong, and not just wordy. After "12+" the next press is
; not necessarily a value at all - it can be another operator, CLR, a menu, or
; Ans - so the screen was telling the user something that was not true. A real
; calculator does not narrate; it shows the expression and waits. So line 2 is
; simply cleared, and the only things that ever appear on it are the ones that
; mean something: the answer, an error, a menu list, or a confirmation note.
;
; RX_P1 and RX_P2 are still accepted so an older partner board cannot upset
; this one, but they no longer put words on the screen.
; In one-line mode there is no line 2 to blank: the row is not being driven at
; all, and writing sixteen spaces to it would only switch it back on to show
; them.
SHOW_PROMPT:    JNB F_1ROW,SP_TWO
                LJMP LCD_ONE
SP_TWO:         MOV DPTR,#MSG_BLANK
                LJMP SHOW_LINE2

; Print a zero-terminated code string on a line, then blank the rest of it.
SHOW_LINE1:     MOV A,#LINE1
                LCALL LCD_WCMD
                SJMP SHOW_TEXT
SHOW_LINE2:     LCALL LCD_TWO
                MOV A,#LINE2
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
; ONE-LINE AND TWO-LINE MODE                  Topic 2 basic 1 and 2, and extra 2
;-------------------------------------------------------------------------------
; C 9 and C 0 on the Topic 1 keypad. They are a PAIR OF MODES, not two screens
; that have to be dismissed, and the difference between them is made at the LCD
; controller rather than by leaving a row empty:
;
;   C 9  function set with N = 0 (CMD_FUNC1). The HD44780 is now a ONE-line
;        display - it stops multiplexing the bottom row of the module
;        altogether, so that row goes dark rather than merely blank. A finished
;        sum is then laid out as "1+1= 2" on that single row.
;   C 0  function set with N = 1 (CMD_FUNC). Both rows are driven again and a
;        finished sum goes back to being an equation over its answer.
;
; ONE LINE IS A REQUEST, NOT A PROMISE. If the equation and the answer together
; will not fit in the fifteen columns line 1 can show, RX_ANSEND falls back to
; two rows for that sum and LCD_TWO turns the bottom row back on to carry it:
;
;       C 9, then 1+1#              C 9, then 12345*6789#
;       +----------------+          +----------------+
;       |1+1= 2          |          |12345*6789=     |
;       |                | dark     |83810205        |
;       +----------------+          +----------------+
;
; THEY USED TO BLOCK, and that is the whole of the "C 9 and C 0 are very laggy"
; report. Each one put a fixed string up, sent BK_HOLD, and sat in WAIT_ANY
; until a key came back from the keypad board; on the way out it re-sent a
; four-command function set that ended in a CLEAR, redrew the entire screen, and
; then held the green LED for a further SECOND before the main loop ran again.
; Worse, the BK_RUN that ended the wait was sent INSIDE it - so the keypad board
; was already live for that whole second and everything typed into it queued in
; the ring and arrived late. And in the other direction, the gap between the
; keypad board sending 018H and hearing BK_HOLD was a window in which a quick
; key was BOTH typed into the equation there AND eaten as the dismissing key
; here, which is the "it does something strange if you press C 9 twice" fault.
;
; None of that is needed for a setting. The mode is applied here, nothing is
; held, no key is swallowed, and the main loop is back within a few
; milliseconds - the only bus traffic is one function set, and only when the
; mode actually changed.
;
; The strings are still shown, because they are Topic 2 basic functions 1 and 2 -
; "a string of characters or symbols on 1 line" and "on 2 lines" - but they are
; now the CONFIRMATION that the mode is on, in the same place every other C-menu
; option puts its confirmation. The next key simply draws the equation over
; them; there is nothing to escape from.
;===============================================================================
STRING_ONE:     SETB F_1ROW
                LCALL LCD_ONE              ; the bottom row stops being driven
                MOV DPTR,#MSG_1LINE
                LJMP SHOW_LINE1            ; overwrites all 16 columns of it

STRING_TWO:     CLR F_1ROW
                LCALL LCD_TWO
                MOV DPTR,#MSG_2LINE_A
                LCALL SHOW_LINE1
                MOV DPTR,#MSG_2LINE_B
                LJMP SHOW_LINE2

; THE PRANK - Topic 2 additional function "display some patterns".
; A fake error, a loading bar that fills one block at a time, then the reveal.
; The bar and the faces are all custom characters, so this is still an animated
; pattern; it just happens to be a joke as well.
;
; The bar does not jump a whole block at a time. The block at the leading edge
; grows through all four custom heights first, so the fill looks continuous -
; that is what CH_BAR1, CH_BAR3 and CH_BAR5 are for. CNT1 counts whole blocks,
; CNT2 the four sub-steps within the one still growing.
;
; THE SCREEN IS CLEARED BEFORE ANYTHING ELSE HAPPENS, and that is the point.
; "Computing..." went up on line 2 the moment the '=' arrived, because at that
; moment a real answer was still the only thing that could follow. The prank
; byte says otherwise, so the first thing done with it is to wipe that away:
; press '=' on an armed calculator and the screen goes straight to
;
;       !! SYSTEM ERROR
;
; with red lit under it. It used to spend the whole red blink still promising an
; answer it was never going to give, which is the one thing a fake crash must
; not do.
;
; The blink sits HERE rather than in ML_D14 for exactly that reason - it has to
; happen after the fake error is on the screen, not before.
JOKE_DEMO:      LCALL LCD_TWO              ; the bar needs the bottom row
                MOV A,#CMD_CLEAR
                LCALL LCD_WCMD
                MOV DPTR,#MSG_PRANK1
                LCALL SHOW_LINE1
                LCALL ERROR_SIGNAL         ; red, over the error it belongs to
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
PD_EDGE:        MOV A,CNT2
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
                LCALL JOKE_WAIT            ; hold it, but do not eat the key
                RET

; Hold the reveal until something arrives - WITHOUT taking the link, and without
; swallowing what arrives.
;
; WAIT_ANY, which the two string screens use, sends LINK_HOLD first. The partner
; board then forwards the key instead of acting on it, and this board throws it
; away when it comes. On a demo screen that is right: the key means nothing more
; than "I have seen it".
;
; After GOTCHA it is wrong, and it is the whole of the "the prank is missing"
; fault. The joke stands where an ANSWER would have stood, so the next key is
; the start of the next sum and has to reach the calculator. Holding the link
; ate it at both ends - the partner board did not act on it and this board
; discarded it - so pressing a key did nothing except put the OLD equation back
; on the screen, and the sum you meant to start had to be typed a second time.
;
; The link is left alone here, so the partner board handles that key normally
; and sends its 002H and its digit; and the byte that ended the wait is PUT BACK
; with PEND_BYTE, which is exactly what PEND_BYTE is for - GET_BYTE looks there
; before it looks at the ring. The main loop then sees it as though this routine
; had never run.
JOKE_WAIT:      LCALL GET_BYTE
                JNC JOKE_WAIT
                MOV PEND_BYTE,A            ; put it back for the main loop
                RET

; ASK THE CONTROLLER FOR ONE DISPLAY LINE OR FOR TWO.
;
; LCD_ONE  N = 0: the module stops multiplexing the bottom row altogether, so
;                 that row goes DARK rather than merely blank.
; LCD_TWO  N = 1: both rows are driven again.
;
; A mode that is already in force costs nothing at all - LCD_LINES is checked
; first and the routine returns without touching the bus. Every routine that
; addresses LINE2 calls LCD_TWO on the way in, so the bottom row switches itself
; back on for anything that genuinely needs it - a menu, a note, an error, the
; password field, or an answer too long to sit beside its equation - and stays
; dark the rest of the time.
;
; NEITHER ONE CLEARS THE SCREEN, and that is deliberate. SD_RECONFIG, which
; these two replace, ended with CMD_CLEAR: a 1.52 ms command that wiped line 1
; just after it had been drawn, so the caller had to draw everything a second
; time. Every caller here overwrites all sixteen columns of the line it is about
; to use, so there is nothing left over to clear.
;
; A function set does not touch display on/off or the entry mode, but some
; modules come back from an N change with them scrambled, so both are re-sent on
; a real change. CGRAM survives it, so the custom symbols still print.
; A is destroyed; nothing else is.
LCD_ONE:        MOV A,LCD_LINES
                JZ LCD_N_SAME              ; already one line
                MOV LCD_LINES,#0
                MOV A,#CMD_FUNC1
                SJMP LCD_N_SET
LCD_TWO:        MOV A,LCD_LINES
                JNZ LCD_N_SAME             ; already two lines
                MOV LCD_LINES,#1
                MOV A,#CMD_FUNC
LCD_N_SET:      LCALL LCD_WCMD
                MOV A,#CMD_ON
                LCALL LCD_WCMD
                MOV A,#CMD_ENTRY
                LCALL LCD_WCMD
LCD_N_SAME:     RET


;===============================================================================
; INDICATOR LEDS
;===============================================================================
; Error signature: the red LED lights ONCE, for about TWO SECONDS, and goes out.
; Every error uses it - a result that arrived beginning "ERR", and a password
; refused on the partner board's lock screen - so red means one thing and looks
; the same whichever way the error arose.
;
; It runs the same loop as SUCCESS_SIGNAL, in the same 250 ms steps, but holds
; for ERR_HOLD rather than OK_HOLD - two seconds against one. See those two
; constants for why red is the slower of the pair.
;
; It has been wrong in both directions. It was once LEFT ON so a bad result
; stayed flagged, and that looked broken on the bench: red sat lit until the
; next equation, and pressing RESET turned it off and left it off, because
; PORT_INIT clears the port. Red not matching itself either side of a reset is
; worse than red not persisting. It was then three blinks, which is a third of
; a second of light and a second of waiting for the board underneath it - long
; enough that a partner board sending a screen behind it could overrun the
; 32-slot serial ring.
;
; One blink is what is actually being asked of it: something went wrong, just
; now. A signature you read as it happens, not a state you read afterwards.
;
; R3 is free here for the same reason it is free in SUCCESS_SIGNAL: RX_ANSEND
; has finished with the buffers by the time it calls either of them.
ERROR_SIGNAL:   SETB LED_ERROR
                MOV R3,#ERR_HOLD
ES_LOOP:        MOV R5,#250
                LCALL DELAY_MS             ; ERR_HOLD x 250 ms
                DJNZ R3,ES_LOOP
                CLR  LED_ERROR
                RET

; Success signature: green held steady for about a second, then out.
;
; It has been wrong in both directions. It was once held for a second and then
; LEFT ON until the next new line, so it sat lit for as long as the answer was
; on screen and read as a fault rather than a signal. Cutting it to a fifth of a
; second fixed that and went too far the other way - the flash was over before
; you had finished reading the answer, which is the "green LED is too fast"
; report. A second is long enough to be seen and read as "that worked", and it
; still goes out on its own, so it never means anything after it has gone.
;
; R3 is free here: RX_ANSEND has finished with the buffers by the time it calls
; this, and ERROR_SIGNAL uses it the same way from the same place.
SUCCESS_SIGNAL: MOV R3,#OK_HOLD
SS_LOOP:        MOV R5,#250
                LCALL DELAY_MS             ; OK_HOLD x 250 ms
                DJNZ R3,SS_LOOP
                CLR LED_OK
                RET

;===============================================================================
; LCD DRIVER
;===============================================================================
; P1 is the LCD data bus, so it starts as an output holding 0.
; P2 carries the four indicators. They are ACTIVE HIGH - SETB lights one, CLR
; puts it out - so writing 0 starts every one of them off. P2.4..P2.7 are not
; wired and stay low.
; P0 is not wired on this board and is left alone.
;
; P3 does two unrelated jobs and is the one to be careful with:
;   bit  0    RxD, the wire from the Topic 1 board -> must be written 1
;   bits 1-4  unused
;   bits 5-7  RS, RW, E, the LCD control lines     -> must idle at 0
; 01FH does both in one write. A pin only reads back properly once a 1 has been
; written to it, which is the Ch3a rule; RxD needs that. Writing 0FFH instead
; would strobe E high on the way past and clock a stray command into the LCD.
PORT_INIT:      MOV LCD_BUS,#000H
                MOV LED_BUS,#000H          ; all four indicators off
                MOV P3,#01FH               ; RxD high, RS / RW / E low
                RET

LCD_INIT:       MOV R5,#20                 ; the module needs >15 ms after VCC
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
                MOV LCD_LINES,#1           ; CMD_FUNC above is N = 1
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

; Write R4 spaces. Never called with R4 = 0; SE_DONE tests for that first.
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
; MESSAGES
;-------------------------------------------------------------------------------
; Every one of these is 16 characters or fewer, the width of the module.
; SHOW_TEXT pads whatever is left of the line, but a longer string would simply
; run off the right-hand edge.
;===============================================================================
MSG_HOME1:      DB '  ',CH_SMILE,' Group A ',CH_SMILE,0
MSG_HOME2:      DB '   Calculator ',CH_HEART,0
; Line 2 while an equation is being typed is blank, and stays blank until there
; is something real to put on it. Only "Computing..." interrupts that, and only
; for as long as the answer takes.
MSG_BLANK:      DB 0                       ; line 2 while typing - see SHOW_PROMPT
MSG_WAIT:       DB 'Computing...',0
;                 Equation is full   = 16, the full width of the line
MSG_LONG:       DB 'Equation is full',0
; The C menu and its option list live on the Topic 1 board - see the note by
; the protocol EQUs at the top of this file.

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

; The string screens. Both mix letters, digits and symbols, and both use CGRAM
; characters, so the custom symbols are on show as well.
;                 0123456789012345   = 16, the full width of the line
; The two string screens, worded exactly as the user manual specifies. Each is
; 16 characters or fewer and each mixes letters, digits and symbols, so "a
; string of characters OR symbols" is answered by the same screen. The second
; line of the two-line screen also carries four CGRAM characters.
;                 1-LINE: ABC 123+   = 16, the full width of the line
MSG_1LINE:      DB '1-LINE: ABC 123+',0
;                 2-LINE: ABC 123+   = 16
MSG_2LINE_A:    DB '2-LINE: ABC 123+',0
;                 DEF 456 [sqrt][2] [heart][smile]   = 13
MSG_2LINE_B:    DB 'DEF 456 ',CH_SQRT,CH_SQ2,' ',CH_HEART,CH_SMILE,0

MSG_PRANK1:     DB '!! SYSTEM ERROR',0
MSG_PRANK2:     DB 'GOTCHA!  ',CH_SMILE,CH_HEART,0
MSG_PRANK3:     DB 'Just kidding :)',0

                END

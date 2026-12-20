# 8051 Calculator — two AT89S52 linked by UART

UGEA2633 Microprocessor & Microcontroller System, June 2026 session (UTAR), Group 19.

A keypad-and-LCD calculator built from **two AT89S52 microcontrollers** (8051 family),
as the assignment required. The two chips talk over a **UART** link: Board A reads the
keypad and does all the maths, and Board B drives the LCD, menus and LEDs. Both run at
**11.0592 MHz**. Everything is written in 8051 assembly (about 8,000 lines across three
programs) and built on breadboards. The assembly code was written with AI coding tools;
see *My role*.

As an extra, I also made a **single-board version** that runs everything on one AT89S52.
It is not the main design.

<p>
  <img src="photos/two-board-two-chips.jpg" width="100%" alt="The two-board calculator from above: two AT89S52 chips, each with its own 11.0592 MHz crystal, LCD showing ACCESS GRANTED / Welcome back">
</p>
<p><em>The real circuit, with <strong>two AT89S52 chips</strong>. Left chip: Board B, which drives the LCD and the four LEDs.
Right chip, beside the keypad: Board A, which reads the keypad and does the maths. Each chip has its own 11.0592 MHz crystal.</em></p>

<p>
  <img src="photos/two-board-35x5.jpg" width="49%" alt="Two-board calculator showing 35x5=175 on the LCD">
  <img src="photos/single-board-welcome.jpg" width="49%" alt="Single-board calculator showing ACCESS GRANTED / WELCOME BACK">
</p>
<p><em>Left: the two-board (two-8051) calculator, the main design. Right: the extra single-board version.</em></p>

## Features

- **Two 8051 chips, as the brief requires**: a keypad/compute board and a display
  board, each with its own AT89S52, linked over a two-wire **UART** (one wire each way)
- **16-bit arithmetic**: + − × ÷, modulus, x<sup>y</sup>, square, square root, 10<sup>x</sup>,
  with overflow and divide-by-zero checks
- **Bitwise logic**: AND, OR, XOR, NAND, NOR, XNOR, NOT
- **Number bases**: answers shown in decimal, hexadecimal or binary
- **Scrolling menus** on a 16×2 LCD, with custom CGRAM characters
- **Password lock**, a lockout after three wrong tries, and a power-save sleep
- **Status LEDs** and eight specific error messages
- Extra: a **single-board version** that runs everything on one AT89S52

## My role

Group project with one teammate. My part:

- Came up with the calculator's features and how they work
- Designed, built and tested both boards (keypad input and display), and wired them into the combined two-board circuit
- Tested on real hardware and in MCU 8051 IDE, and reported the bugs I found

The assembly code and the HTML docs were produced with AI coding tools (Claude Code)
under my direction.

These are the final versions of the programs printed in **Appendix (iii)** of the
submitted slides.

## The code

**Main design: two boards, two AT89S52**

| File | What it is | Slides (Appendix iii) |
|---|---|---|
| [`two-board/input_latest.asm`](two-board/input_latest.asm) | Board A: keypad + all the maths. No LCD; sends everything over UART | pp. 155–264 |
| [`two-board/output_latest.asm`](two-board/output_latest.asm) | Board B: LCD display, menus, password, power save, LEDs | pp. 265–348 |

**Extra: single board, one AT89S52**

| File | What it is | Slides (Appendix iii) |
|---|---|---|
| [`single-board/combined_calculator.asm`](single-board/combined_calculator.asm) | Everything on one AT89S52 (keypad + LCD) | pp. 349–454 |

Each `.asm` has its assembled `.hex` next to it — that is the file to burn.

### Two-board wiring (UART link)

```
Board A pin 11 (TxD, P3.1)  ---->  Board B pin 10 (RxD, P3.0)
Board A pin 10 (RxD, P3.0)  <----  Board B pin 11 (TxD, P3.1)
GND                         ----   GND
```

The forward wire carries the equation and the answer; the back wire tells the
keypad board when the display is locked or asleep. Both boards must use the same
11.0592 MHz crystal.

### Single-board wiring (extra version)

```
LCD D0..D7    P1.0..P1.7      LCD RS/RW/E   P3.5 / P3.6 / P3.7
Keypad rows   P2.0..P2.3      columns       P2.4..P2.7
```

The full pinout is in the header comment of each `.asm` file.

## Building

Open the `.asm` in MCU 8051 IDE and assemble, or from the command line:

```
mcu8051ide --assemble input_latest.asm
```

This writes `.hex`, `.lst` and `.bin` next to the source. Burn the **`.hex`**, not
the `.bin`: the IDE's `.bin` export is not reliable.

## Docs

| | |
|---|---|
| [`docs/two-board/calculator-user-manual.html`](docs/two-board/calculator-user-manual.html), [`8051-calculator-manual.pdf`](docs/two-board/8051-calculator-manual.pdf) | User manual: every key, menu and error message |
| [`docs/two-board/combined_circuit.html`](docs/two-board/combined_circuit.html) | Two-board circuit and how the link works |
| [`docs/two-board/input_latest_explained.html`](docs/two-board/input_latest_explained.html), [`output_latest_explained.html`](docs/two-board/output_latest_explained.html) | Walk-through of each program |
| [`docs/two-board/output_function_map.html`](docs/two-board/output_function_map.html) | Map of the display board's routines |
| [`docs/two-board/demo-script.html`](docs/two-board/demo-script.html) | The demonstration script |
| [`docs/two-board/combined_actual_circuit.pdf`](docs/two-board/combined_actual_circuit.pdf) | Photos of the real two-board circuit |
| [`docs/single-board/display_design.html`](docs/single-board/display_design.html) | Display design notes |
| [`docs/single-board/output-circuit-diagram.pdf`](docs/single-board/output-circuit-diagram.pdf) | Photos of the real single-board circuit |
| [`photos/`](photos/) | Hardware photos, and hand-written pin maps for the input and output boards |

HTML docs are self-contained: download and open them in a browser.

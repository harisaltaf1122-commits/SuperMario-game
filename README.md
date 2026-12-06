# SuperMario-game
Super Mario Engine

A 16-bit real-mode platform game written in x86 Assembly (NASM + DOSBox)

EL2003 – Computer Organization and Assembly Language (Fall 2026) · Semester Project National University of Computer & Emerging Sciences (FAST-NUCES), Chiniot-Faisalabad Campus

Developer: Haris Altaf

Overview

Super Mario Engine is a side-scrolling platformer built entirely in 16-bit x86 assembly as a single-segment DOS .COM program. It runs in VGA Mode 13h (320×200, 256 colours), uses an off-screen frame buffer for flicker-free rendering, and replaces the BIOS keyboard and timer interrupts with custom handlers for smooth multi-key input and CPU-independent frame pacing.

Features
VGA Mode 13h graphics with a 64 KB off-screen frame buffer (REP STOSW / REP MOVSW)
60×12 tile level with a one-way, right-only scrolling camera
Custom INT 09h keyboard handler with a 128-byte multi-key state table
Custom INT 1Ch timer handler for fixed-rate game ticks
8.8 fixed-point player physics: acceleration, friction, running, gravity, variable jump height
Axis-by-axis tile collision, pit detection and flag-pole detection
Goombas, Koopas and kickable shells
? blocks, breakable bricks, coins and the mushroom power-up (Small ↔ Super Mario)
32-bit score, coins, lives, a 300-second level timer and a HUD
Jump-table state machine: Title, Playing, Paused, Dying, Life Lost, Win, Level Complete, Game Over
My Contribution — Modules 6 to 10

Phase 2 (Scrolling), Phase 3 (Hardware Interrupts) and Phase 4 (Player Physics & Collisions)

Module	Area	Key procedures / details
6	Camera & Scrolling	UpdateCamera, world-to-screen translation (screen_x = world_x - camera_x), follow trigger at x ≥ 160, right-only scrolling, invisible left wall, end-of-level clamp (640 px), smooth pixel-offset scrolling
7	Keyboard Interrupt Handler	InstallInterrupts / RestoreInterrupts (INT 21h AH=35h/25h), custom INT 09h ISR (isr_keyboard) reading port 60h, ignores the E0h extended prefix, bit-7 key-release detection, EOI (OUT 20h, 20h) + IRET, 128-byte key_state / key_edge tables, ConsumeKey (atomic XCHG), ClearKeyEdges
8	Timer & Game Clock	Custom INT 1Ch ISR (isr_timer) that increments timer_ticks and chains to the original handler with a far jump, WaitNextTick for frame pacing, 1-second countdown (TICKS_PER_SEC = 18) in StatePlaying
9	Player Movement & Physics	8.8 fixed-point movement in UpdateMario (mario_x_px/frac, mario_vx/vy), walk and Shift-run speed caps, acceleration, friction, faster braking when reversing, ground-only jumping (no double jump), variable jump height (JUMP_CUTOFF), gravity
10	Collision Detection	CheckRectOverlap (AABB test), horizontal-then-vertical tile collision in UpdateMario, CheckMarioVertSpan, CheckMarioSpecialTiles, TestSpecialPoint, pit-fall detection (y ≥ 192), flag-pole overlap
Commits
Implemented INT 09h keyboard ISR with 128-byte multi-key state table
Added INT 1Ch timer interrupt chaining and WaitNextTick frame pacing
Implemented 8.8 fixed-point Mario physics, run speed and variable jump
Added axis-by-axis tile collision, CheckRectOverlap and pit detection
Implemented one-way scrolling camera with left wall and right clamp
Key concepts
Saving and restoring IVT vectors with INT 21h (AH=35h / 25h)
Why the EOI (20h to port 20h) is required in the IRQ1 handler
Handling the E0h prefix sent with arrow keys
How ConsumeKey prevents missed keypresses
8.8 fixed-point addition with ADD / CBW / ADC
Why X and Y collisions are resolved separately
Module Map (all 15 modules)
Modules	Phase	Area
1 – 5	Phases 1–2	Program skeleton & constants, VGA Mode 13h primitives, level map & tiles, sprites, off-screen frame buffer
6 – 10	Phases 2–4	Scrolling camera, keyboard & timer interrupts, player physics, collision detection
11 – 15	Phases 4–5	Enemies & shells, blocks/coins/mushroom, score/HUD, state machine & screens, win/lose/restart & clean exit
Build & Run

Requirements: NASM and DOSBox v0.74-3 or later.

bat
nasm -f bin mario.asm -o MARIO.COM

In DOSBox:

bat
cycles=max
MARIO.COM

Frame pacing is locked to the INT 1Ch timer (WaitNextTick), so cycles=max (or cycles=20000) removes rendering lag without speeding up the game.

Controls
Key	Scan code	Action
← / →	4Bh / 4Dh	Walk left / right (screen scrolls right past x = 160; never scrolls left)
Left / Right Shift	2Ah / 36h	Hold while moving to run
Space	39h	Jump from solid ground (tap = short hop, hold = full jump / higher stomp bounce)
↑ / ↓	48h / 50h	Move selection on the Title screen
Enter	1Ch	Select menu item / continue from Level Complete or Game Over
P	19h	Pause / resume
Esc	01h	Back to Title from gameplay or pause; exit to DOS from Title
Repository Structure
.
├── mario.asm    # complete NASM source (all 15 modules)
└── README.md
Author

Haris Altaf EL2003 COAL — Fall 2026, FAST-NUCES Chiniot-Faisalabad

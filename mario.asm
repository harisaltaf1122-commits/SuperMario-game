; ============================================================================
; SUPER MARIO ENGINE - EL2003 COAL Semester Project
; Assembler: NASM (-f bin mario.asm -o MARIO.COM)
; Emulator : DOSBox v0.74-3 or later
; Concepts : Pure 8086 instructions, VGA Mode 13h (0A000h), Off-screen
;            buffer (REP STOSW/MOVSW), Stack parameters, INT 10h/21h,
;            Hardware Interrupts (INT 09h keyboard, INT 1Ch timer).
; ============================================================================

bits 16
org 100h

; ============================================================================
; MODULE 1: CONSTANTS (EQU)
; ============================================================================

SCREEN_W        equ 320
SCREEN_H        equ 200
PLAY_H          equ 192
TILE_SIZE       equ 16
LEVEL_W         equ 60
LEVEL_H         equ 12
LEVEL_SIZE      equ 720             ; 60 x 12 tiles
WORLD_W_PX      equ 960             ; 60 x 16 pixels
MAX_CAMERA_X    equ 640             ; 960 - 320
CAM_MID_X       equ 160

; VGA Mode 13h Palette Colors
COL_BLACK       equ 0
COL_DARKBLUE    equ 1
COL_DARKGREEN   equ 2
COL_BROWN       equ 6
COL_DARKGRAY    equ 8
COL_BLUE        equ 9
COL_GREEN       equ 10
COL_RED         equ 12
COL_YELLOW      equ 14
COL_WHITE       equ 15
COL_BRICK       equ 41
COL_ORANGE      equ 42
COL_STAIR       equ 43
COL_PIPEHI      equ 47
COL_SKIN        equ 66
COL_SKY         equ 78

; Tile Codes (Appendix A.2)
TILE_SKY        equ 0
TILE_GROUND     equ 1
TILE_BRICK      equ 2
TILE_Q_COIN     equ 3
TILE_Q_MUSH     equ 4
TILE_EMPTY      equ 5
TILE_PIPE_TL    equ 6
TILE_PIPE_TR    equ 7
TILE_PIPE_BL    equ 8
TILE_PIPE_BR    equ 9
TILE_STAIR      equ 10
TILE_COIN       equ 11
TILE_FLAG       equ 12

; Keyboard Scan Codes (Appendix A.3)
KEY_ESC         equ 01h
KEY_ENTER       equ 1Ch
KEY_P           equ 19h
KEY_LSHIFT      equ 2Ah
KEY_RSHIFT      equ 36h
KEY_SPACE       equ 39h
KEY_UP          equ 48h
KEY_LEFT        equ 4Bh
KEY_RIGHT       equ 4Dh
KEY_DOWN        equ 50h

; Game States (Section 5.12)
STATE_TITLE     equ 0
STATE_PLAYING   equ 1
STATE_PAUSED    equ 2
STATE_DYING     equ 3
STATE_LIFELOST  equ 4
STATE_WINSEQ    equ 5
STATE_COMPLETE  equ 6
STATE_GAMEOVER  equ 7
STATE_EXIT      equ 8

; Game Limits (Appendix A.4)
START_LIVES     equ 3
MAX_LIVES       equ 99
START_TIME      equ 300
TICKS_PER_SEC   equ 18              ; INT 1Ch runs at ~18.2 ticks/sec
INVULN_TICKS    equ 36              ; ~2 seconds
FLAT_TICKS      equ 18              ; ~1 second
SHELL_GRACE     equ 8               ; 8 frames
DEATH_TICKS     equ 27              ; ~1.5 seconds
LIFELOST_TICKS  equ 36              ; ~2 seconds
MAX_ENEMIES     equ 8
ENEMY_REC_SIZE  equ 16

; Enemy Record Field Offsets (16 bytes each)
EN_TYPE         equ 0               ; 0=dead, 1=Goomba, 2=Koopa
EN_STATE        equ 1               ; 0=wait, 1=walk, 2=flat, 3=shell, 4=slide
EN_X_PX         equ 2               ; dw world X (pixels)
EN_X_FRAC       equ 4               ; db X fraction
EN_Y_FRAC       equ 5               ; db Y fraction
EN_Y_PX         equ 6               ; dw world Y (pixels)
EN_VX           equ 8               ; dw 8.8 signed X speed
EN_VY           equ 10              ; dw 8.8 signed Y speed
EN_TIMER        equ 12              ; dw timer
EN_DIR          equ 14              ; db 0=left, 1=right

; Physics Constants (8.8 fixed point, responsive at 18.2 FPS)
WALK_ACCEL      equ 00C0h           ; +0.75 px/frame
FRICTION        equ 0080h           ; +0.50 px/frame
BRAKE_ACCEL     equ 0140h           ; +1.25 px/frame
MAX_WALK_SPD    equ 0280h           ; +2.50 px/frame
MAX_RUN_SPD     equ 0400h           ; +4.00 px/frame
GRAVITY         equ 00A0h           ; +0.625 px/frame
JUMP_SPEED      equ 0F700h          ; -9.00 px/frame (~3.8-4 tiles jump)
JUMP_CUTOFF     equ 0FD00h          ; -3.00 px/frame (short hop)
MAX_FALL_SPD    equ 0600h           ; +6.00 px/frame
STOMP_BOUNCE    equ 0FB00h          ; -5.00 px/frame
STOMP_BOUNCE_HI equ 0F880h          ; -7.50 px/frame (Space held)
DEATH_HOP_SPD   equ 0F900h          ; -7.00 px/frame
GOOMBA_SPD      equ 00C0h           ; +0.75 px/frame
GOOMBA_SPD_NEG  equ 0FF40h          ; -0.75 px/frame
KOOPA_SPD       equ 0140h           ; +1.25 px/frame
KOOPA_SPD_NEG   equ 0FEC0h          ; -1.25 px/frame
SHELL_SPD       equ 0480h           ; +4.50 px/frame
SHELL_SPD_NEG   equ 0FB80h          ; -4.50 px/frame
MUSH_SPD        equ 0180h           ; +1.50 px/frame

; ============================================================================
; PROGRAM ENTRY & MAIN STATE-MACHINE LOOP
; ============================================================================
start:
    cld

    ; Shrink COM block to 64 KB and allocate a second 64 KB frame buffer
    mov ah, 4Ah
    mov bx, 1000h
    int 21h

    mov ah, 48h
    mov bx, 1000h
    int 21h
    jc .use_fallback
    mov [fb_seg], ax
    mov byte [fb_allocated], 1
    jmp .init_hw
.use_fallback:
    mov ax, cs
    add ax, 1000h
    mov [fb_seg], ax
    mov byte [fb_allocated], 0

.init_hw:
    call InitVideoMode

    ; Get BIOS 8x8 ROM font address (ES:BP) via INT 10h
    push es
    mov ax, 1130h
    mov bh, 03h
    int 10h
    mov [font_seg], es
    mov [font_off], bp
    pop es

    call InstallInterrupts

    mov byte [game_state], STATE_TITLE
    mov byte [menu_choice], 0

; Main loop: wait for 1 timer tick, then run current state via jump table
main_loop:
    cmp byte [game_state], STATE_EXIT
    je exit_program

    call WaitNextTick

    xor bx, bx
    mov bl, [game_state]
    shl bx, 1
    mov ax, [state_jump_table + bx]
    call ax

    jmp main_loop

; Clean exit: restore interrupts, restore text mode, free memory, return to DOS
exit_program:
    call RestoreInterrupts
    call RestoreTextMode

    cmp byte [fb_allocated], 0
    je .dos_exit
    push es
    mov es, [fb_seg]
    mov ah, 49h
    int 21h
    pop es

.dos_exit:
    mov ax, 4C00h
    int 21h

; ============================================================================
; MODULE 2 & 5: VIDEO MODE, FRAME BUFFER & FAST BASIC GRAPHICS
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : InitVideoMode
; Purpose   : Sets VGA Mode 13h (320x200, 256 colors) via INT 10h
; Inputs    : None
; Outputs   : None
; Registers : None changed
; ----------------------------------------------------------------------------
InitVideoMode:
    push ax
    mov ax, 0013h
    int 10h
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : RestoreTextMode
; Purpose   : Restores 80x25 text mode (03h) via INT 10h
; Inputs    : None
; Outputs   : None
; Registers : None changed
; ----------------------------------------------------------------------------
RestoreTextMode:
    push ax
    mov ax, 0003h
    int 10h
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : ClearFrameBuffer
; Purpose   : Fills the 64,000-byte off-screen buffer with REP STOSW
; Inputs    : [bp+4] = fill color
; Outputs   : Off-screen buffer cleared
; Registers : None changed
; ----------------------------------------------------------------------------
ClearFrameBuffer:
    push bp
    mov bp, sp
    push ax
    push cx
    push di
    push es

    mov es, [fb_seg]
    xor di, di
    mov al, [bp+4]
    mov ah, al
    mov cx, 32000
    cld
    rep stosw

    pop es
    pop di
    pop cx
    pop ax
    pop bp
    ret 2

; ----------------------------------------------------------------------------
; Name      : CopyFrameBuffer
; Purpose   : Copies off-screen buffer to VGA memory 0A000h with REP MOVSW
; Inputs    : None
; Outputs   : Screen updated without flicker
; Registers : None changed
; ----------------------------------------------------------------------------
CopyFrameBuffer:
    push ax
    push cx
    push si
    push di
    push ds
    push es

    mov ax, 0A000h
    mov es, ax
    mov ds, [cs:fb_seg]
    xor si, si
    xor di, di
    mov cx, 32000
    cld
    rep movsw

    pop es
    pop ds
    pop di
    pop si
    pop cx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : PutPixel
; Purpose   : Draws one clipped pixel using shifts (y*256 + y*64 + x)
; Inputs    : [bp+8]=x, [bp+6]=y, [bp+4]=color
; Outputs   : Pixel written to frame buffer
; Registers : None changed
; ----------------------------------------------------------------------------
PutPixel:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push di
    push es

    mov ax, [bp+8]
    cmp ax, 0
    jl .done
    cmp ax, SCREEN_W
    jge .done

    mov bx, [bp+6]
    cmp bx, 0
    jl .done
    cmp bx, SCREEN_H
    jge .done

    mov di, bx
    mov cl, 8
    shl di, cl
    mov cl, 6
    shl bx, cl
    add di, bx
    add di, ax

    mov es, [fb_seg]
    mov al, [bp+4]
    mov [es:di], al

.done:
    pop es
    pop di
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6

; ----------------------------------------------------------------------------
; Name      : FillRect
; Purpose   : Draws a clipped filled rectangle into frame buffer via REP STOSB
; Inputs    : [bp+12]=x, [bp+10]=y, [bp+8]=w, [bp+6]=h, [bp+4]=color
; Outputs   : Rectangle rendered
; Registers : None changed
; ----------------------------------------------------------------------------
FillRect:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov ax, [bp+12]                 ; x1
    mov bx, ax
    add bx, [bp+8]                  ; x2
    mov si, [bp+10]                 ; y1
    mov dx, si
    add dx, [bp+6]                  ; y2

    ; Off-screen reject
    cmp ax, SCREEN_W
    jl .c1
    jmp .done
.c1:
    cmp bx, 0
    jg .c2
    jmp .done
.c2:
    cmp si, SCREEN_H
    jl .c3
    jmp .done
.c3:
    cmp dx, 0
    jg .c4
    jmp .done
.c4:

    ; Clamp to screen limits
    cmp ax, 0
    jge .x1_ok
    xor ax, ax
.x1_ok:
    cmp bx, SCREEN_W
    jle .x2_ok
    mov bx, SCREEN_W
.x2_ok:
    cmp si, 0
    jge .y1_ok
    xor si, si
.y1_ok:
    cmp dx, SCREEN_H
    jle .y2_ok
    mov dx, SCREEN_H
.y2_ok:

    sub bx, ax                      ; clipped width
    jg .w_ok
    jmp .done
.w_ok:
    sub dx, si                      ; clipped height
    jg .h_ok
    jmp .done
.h_ok:

    ; Start offset = (y1 << 8) + (y1 << 6) + x1
    mov di, si
    mov cl, 8
    shl di, cl
    mov cl, 6
    shl si, cl
    add di, si
    add di, ax

    mov es, [fb_seg]
    mov al, [bp+4]
    cld

.row_loop:
    push di
    mov cx, bx
    rep stosb
    pop di
    add di, SCREEN_W
    dec dx
    jnz .row_loop

.done:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 10

; ----------------------------------------------------------------------------
; Name      : DrawChar
; Purpose   : Fast 8x8 ROM font character renderer using direct ES:DI pointer
; Inputs    : [bp+10]=x, [bp+8]=y, [bp+6]=char, [bp+4]=color
; Outputs   : Character drawn
; Registers : None changed
; ----------------------------------------------------------------------------
DrawChar:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push ds
    push es

    xor ax, ax
    mov al, [bp+6]
    shl ax, 1
    shl ax, 1
    shl ax, 1
    mov si, [font_off]
    add si, ax

    mov es, [fb_seg]
    mov ds, [font_seg]
    mov dx, [bp+8]                  ; current y
    mov ch, 8                       ; 8 rows

.row:
    mov bl, [ds:si]
    inc si
    cmp dx, 0
    jge .y1_ok
    jmp .next_row
.y1_ok:
    cmp dx, SCREEN_H
    jl .y2_ok
    jmp .next_row
.y2_ok:

    ; di = y * 320 + x
    mov di, dx
    mov cl, 8
    shl di, cl
    mov ax, dx
    mov cl, 6
    shl ax, cl
    add di, ax
    mov ax, [ss:bp+10]              ; cur_x
    add di, ax

    mov bh, [ss:bp+4]               ; color
    mov cl, 8
.col:
    shl bl, 1
    jnc .skip
    cmp ax, 0
    jl .skip
    cmp ax, SCREEN_W
    jge .skip
    mov [es:di], bh
.skip:
    inc di
    inc ax
    dec cl
    jnz .col

.next_row:
    inc dx
    dec ch
    jz .done
    jmp .row

.done:
    pop es
    pop ds
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 8

; ----------------------------------------------------------------------------
; Name      : DrawString
; Purpose   : Draws a null-terminated string at (x, y)
; Inputs    : [bp+10]=x, [bp+8]=y, [bp+6]=str offset, [bp+4]=color
; Outputs   : String drawn
; Registers : None changed
; ----------------------------------------------------------------------------
DrawString:
    push bp
    mov bp, sp
    push ax
    push bx
    push si

    mov bx, [bp+10]
    mov si, [bp+6]
.loop:
    xor ax, ax
    mov al, [si]
    cmp al, 0
    je .done
    inc si
    push bx
    push word [bp+8]
    push ax
    push word [bp+4]
    call DrawChar
    add bx, 8
    jmp .loop

.done:
    pop si
    pop bx
    pop ax
    pop bp
    ret 8

; ----------------------------------------------------------------------------
; Name      : DrawNumber32
; Purpose   : Converts 32-bit unsigned value (hi:lo) to decimal digits using
;             repeated division by 10 + stack push/pop and draws it.
; Inputs    : [bp+14]=x, [bp+12]=y, [bp+10]=hi, [bp+8]=lo,
;             [bp+6]=digits, [bp+4]=color
; Outputs   : Decimal number drawn
; Registers : None changed
; ----------------------------------------------------------------------------
DrawNumber32:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si

    mov dx, [bp+10]
    mov ax, [bp+8]
    mov si, [bp+6]
    mov cx, 10

.div_loop:
    mov bx, ax
    mov ax, dx
    xor dx, dx
    div cx                          ; ax = q_hi, dx = rem_hi
    push ax
    mov ax, bx
    div cx                          ; ax = q_lo, dx = digit (0..9)
    mov bx, dx
    pop dx

    add bl, '0'
    xor bh, bh
    push bx
    dec si
    jnz .div_loop

    mov bx, [bp+14]
    mov si, [bp+6]
.draw_loop:
    pop ax
    push bx
    push word [bp+12]
    push ax
    push word [bp+4]
    call DrawChar
    add bx, 8
    dec si
    jnz .draw_loop

    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 12

; ----------------------------------------------------------------------------
; Name      : DrawHeart
; Purpose   : Draws an 8x8 heart icon directly into frame buffer (fast HUD)
; Inputs    : [bp+8]=x, [bp+6]=y, [bp+4]=color
; Outputs   : Heart rendered
; Registers : None changed
; ----------------------------------------------------------------------------
DrawHeart:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov es, [fb_seg]
    mov si, spr_heart_bits
    mov dx, [bp+6]
    mov bh, [bp+4]
    mov ch, 8

.row:
    mov di, dx
    mov cl, 8
    shl di, cl
    mov ax, dx
    mov cl, 6
    shl ax, cl
    add di, ax
    add di, [bp+8]

    mov bl, [si]
    inc si
    mov cl, 8
.col:
    shl bl, 1
    jnc .skip
    mov [es:di], bh
.skip:
    inc di
    dec cl
    jnz .col

    inc dx
    dec ch
    jz .done
    jmp .row

.done:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6

; ============================================================================
; MODULE 3 & 4: LEVEL MAP, TILES & FAST SPRITE RENDERING
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : ResetMap
; Purpose   : Restores level_work from level_orig using REP MOVSB
; Inputs    : None
; Outputs   : level_work = level_orig
; Registers : None changed
; ----------------------------------------------------------------------------
ResetMap:
    push cx
    push si
    push di
    push es

    push ds
    pop es
    mov si, level_orig
    mov di, level_work
    mov cx, LEVEL_SIZE
    cld
    rep movsb

    pop es
    pop di
    pop si
    pop cx
    ret

; ----------------------------------------------------------------------------
; Name      : GetTile
; Purpose   : Maps world pixel (px, py) to tile code in level_work
; Inputs    : [bp+6]=px, [bp+4]=py
; Outputs   : AL = tile code (0..12)
; Registers : AX changed
; ----------------------------------------------------------------------------
GetTile:
    push bp
    mov bp, sp
    push bx
    push cx
    push dx

    mov ax, [bp+4]
    cmp ax, 0
    jl .ret_sky
    cmp ax, PLAY_H
    jge .ret_sky

    mov bx, [bp+6]
    cmp bx, 0
    jl .ret_solid
    cmp bx, WORLD_W_PX
    jge .ret_solid

    mov cl, 4
    shr ax, cl                      ; row = py / 16
    shr bx, cl                      ; col = px / 16

    mov dl, LEVEL_W
    mul dl                          ; ax = row * 60
    add bx, ax
    mov al, [level_work + bx]
    xor ah, ah
    jmp .done

.ret_sky:
    xor ax, ax
    jmp .done
.ret_solid:
    mov ax, TILE_GROUND
.done:
    pop dx
    pop cx
    pop bx
    pop bp
    ret 4

; ----------------------------------------------------------------------------
; Name      : SetTile
; Purpose   : Updates tile code in level_work at (col, row)
; Inputs    : [bp+8]=col, [bp+6]=row, [bp+4]=tile code
; Outputs   : level_work updated
; Registers : None changed
; ----------------------------------------------------------------------------
SetTile:
    push bp
    mov bp, sp
    push ax
    push bx
    push dx

    mov ax, [bp+6]
    cmp ax, 0
    jl .done
    cmp ax, LEVEL_H
    jge .done
    mov bx, [bp+8]
    cmp bx, 0
    jl .done
    cmp bx, LEVEL_W
    jge .done

    mov dl, LEVEL_W
    mul dl
    add bx, ax
    mov al, [bp+4]
    mov [level_work + bx], al

.done:
    pop dx
    pop bx
    pop ax
    pop bp
    ret 6

; ----------------------------------------------------------------------------
; Name      : IsSolidTile
; Purpose   : Returns AL=1 for solid tiles (codes 1..10), else AL=0
; Inputs    : [bp+4]=tile code
; Outputs   : AL = 1 or 0
; Registers : AX changed
; ----------------------------------------------------------------------------
IsSolidTile:
    push bp
    mov bp, sp
    mov ax, [bp+4]
    cmp al, TILE_GROUND
    jb .no
    cmp al, TILE_STAIR
    ja .no
    mov ax, 1
    jmp .done
.no:
    xor ax, ax
.done:
    pop bp
    ret 2

; ----------------------------------------------------------------------------
; Name      : DrawSprite
; Purpose   : Fast 16xH sprite drawer with color 0 transparent, horizontal
;             mirroring (bit 0), invulnerability blink (bit 1), and clipping.
; Inputs    : [bp+12]=sx, [bp+10]=sy, [bp+8]=bitmap, [bp+6]=height,
;             [bp+4]=flags
; Outputs   : Sprite drawn into frame buffer
; Registers : None changed
; ----------------------------------------------------------------------------
DrawSprite:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    ; Blink check (hide on alternate ticks when invulnerable)
    test byte [bp+4], 2
    jz .no_blink
    test byte [timer_ticks], 2
    jz .no_blink
    jmp .done
.no_blink:

    ; Mirror direction setup
    test byte [bp+4], 1
    jz .face_right
    mov word [spr_start], 15
    mov word [spr_step], 0FFFFh     ; -1
    jmp .begin
.face_right:
    mov word [spr_start], 0
    mov word [spr_step], 1

.begin:
    mov es, [fb_seg]
    mov si, [bp+8]
    mov ax, [bp+10]
    mov [spr_y], ax
    mov cx, [bp+6]

.row_loop:
    mov ax, [spr_y]
    cmp ax, 16                      ; stay below HUD
    jge .y_lo_ok
    jmp .skip_row
.y_lo_ok:
    cmp ax, PLAY_H                  ; stay above bottom black bar
    jl .y_hi_ok
    jmp .skip_row
.y_hi_ok:

    push cx
    ; di = spr_y * 320 + sx
    mov di, ax
    mov cl, 8
    shl di, cl
    mov cl, 6
    shl ax, cl
    add di, ax
    mov dx, [bp+12]                 ; cur_x
    add di, dx

    mov bx, [spr_start]
    mov cx, 16
.col_loop:
    cmp dx, 0
    jl .skip_px
    cmp dx, SCREEN_W
    jge .skip_px
    mov al, [si + bx]
    cmp al, 0
    je .skip_px
    mov [es:di], al
.skip_px:
    inc di
    inc dx
    add bx, [spr_step]
    dec cx
    jnz .col_loop
    pop cx

.skip_row:
    add si, 16
    inc word [spr_y]
    dec cx
    jz .done
    jmp .row_loop

.done:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 10

; ----------------------------------------------------------------------------
; Name      : DrawTile
; Purpose   : Draws one 16x16 tile via jump table (fast minimal rectangles)
; Inputs    : [bp+8]=sx, [bp+6]=sy, [bp+4]=tile code
; Outputs   : Tile drawn
; Registers : None changed
; ----------------------------------------------------------------------------
DrawTile:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx

    xor bx, bx
    mov bl, [bp+4]
    cmp bl, TILE_FLAG
    jbe .ok
    jmp DrawTile_Done
.ok:
    shl bx, 1
    mov ax, [tile_jump_table + bx]
    mov bx, [bp+8]                  ; sx
    mov cx, [bp+6]                  ; sy
    jmp ax

DrawTile_Ground:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_BROWN
    push ax
    call FillRect
    cmp cx, 160                     ; grass strip on top ground row
    jne .g_done
    push bx
    push cx
    mov ax, 16
    push ax
    mov ax, 4
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect
.g_done:
    jmp DrawTile_Done

DrawTile_Brick:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_BRICK
    push ax
    call FillRect
    push bx
    mov ax, cx
    add ax, 7
    push ax
    mov ax, 16
    push ax
    mov ax, 1
    push ax
    mov ax, COL_BLACK
    push ax
    call FillRect
    mov ax, bx
    add ax, 7
    push ax
    push cx
    mov ax, 1
    push ax
    mov ax, 8
    push ax
    mov ax, COL_BLACK
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_QBlock:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_ORANGE
    push ax
    call FillRect
    mov ax, bx
    add ax, 4
    push ax
    mov ax, cx
    add ax, 4
    push ax
    mov ax, '?'
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawChar
    jmp DrawTile_Done

DrawTile_Empty:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_DARKGRAY
    push ax
    call FillRect
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    mov ax, 14
    push ax
    push ax
    mov ax, COL_BROWN
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_PipeTL:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect
    mov ax, bx
    add ax, 3
    push ax
    push cx
    mov ax, 4
    push ax
    mov ax, 16
    push ax
    mov ax, COL_PIPEHI
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_PipeTR:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect
    mov ax, bx
    add ax, 9
    push ax
    push cx
    mov ax, 7
    push ax
    mov ax, 16
    push ax
    mov ax, COL_DARKGREEN
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_PipeBL:
    mov ax, bx
    add ax, 2
    push ax
    push cx
    mov ax, 14
    push ax
    mov ax, 16
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect
    mov ax, bx
    add ax, 4
    push ax
    push cx
    mov ax, 3
    push ax
    mov ax, 16
    push ax
    mov ax, COL_PIPEHI
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_PipeBR:
    push bx
    push cx
    mov ax, 14
    push ax
    mov ax, 16
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect
    mov ax, bx
    add ax, 8
    push ax
    push cx
    mov ax, 6
    push ax
    mov ax, 16
    push ax
    mov ax, COL_DARKGREEN
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_Stair:
    push bx
    push cx
    mov ax, 16
    push ax
    push ax
    mov ax, COL_BROWN
    push ax
    call FillRect
    mov ax, bx
    inc ax
    push ax
    mov ax, cx
    inc ax
    push ax
    mov ax, 14
    push ax
    push ax
    mov ax, COL_STAIR
    push ax
    call FillRect
    jmp DrawTile_Done

DrawTile_Coin:
    push bx
    push cx
    mov ax, spr_coin
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call DrawSprite
    jmp DrawTile_Done

DrawTile_Flag:
    mov ax, bx
    add ax, 7
    push ax
    push cx
    mov ax, 2
    push ax
    mov ax, 16
    push ax
    mov ax, COL_DARKGREEN
    push ax
    call FillRect
    cmp cx, 32
    jne .f_done
    mov ax, bx
    push ax
    mov ax, cx
    add ax, 4
    push ax
    mov ax, 7
    push ax
    mov ax, 6
    push ax
    mov ax, COL_WHITE
    push ax
    call FillRect
.f_done:
    jmp DrawTile_Done

DrawTile_Done:
    pop cx
    pop bx
    pop ax
    pop bp
    ret 6

; ----------------------------------------------------------------------------
; Name      : DrawMap
; Purpose   : Draws visible 21 scrolling tile columns, clouds, and castle
; Inputs    : None
; Outputs   : Level rendered to frame buffer
; Registers : None changed
; ----------------------------------------------------------------------------
DrawMap:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; Decorative clouds
    mov ax, 96
    sub ax, [camera_x]
    call DrawCloud
    mov ax, 360
    sub ax, [camera_x]
    call DrawCloud
    mov ax, 620
    sub ax, [camera_x]
    call DrawCloud
    mov ax, 830
    sub ax, [camera_x]
    call DrawCloud

    ; Castle at end of level (world x = 912)
    mov ax, 912
    sub ax, [camera_x]
    cmp ax, SCREEN_W
    jge .no_castle
    push ax
    mov bx, 112
    push bx
    mov bx, 48
    push bx
    push bx
    mov bx, COL_BRICK
    push bx
    call FillRect
    mov bx, ax
    add bx, 16
    push bx
    mov bx, 132
    push bx
    mov bx, 16
    push bx
    mov bx, 28
    push bx
    mov bx, COL_BLACK
    push bx
    call FillRect
.no_castle:

    ; Smooth pixel scroll: first_col = camera_x >> 4, start_x = -(camera_x & 15)
    mov si, [camera_x]
    mov cl, 4
    shr si, cl

    mov ax, [camera_x]
    and ax, 15
    neg ax
    mov [map_sx], ax

    mov di, 1                       ; row 1..11 (row 0 = HUD)
.row_loop:
    mov ax, di
    mov cl, 4
    shl ax, cl
    mov [map_sy], ax

    mov ax, di
    mov dl, LEVEL_W
    mul dl
    mov [map_row_off], ax

    mov bx, [map_sx]
    mov cx, 21
    mov dx, si

.col_loop:
    cmp dx, LEVEL_W
    jge .next_col
    push bx
    mov bx, [map_row_off]
    add bx, dx
    xor ax, ax
    mov al, [level_work + bx]
    pop bx

    cmp al, TILE_SKY
    je .next_col
    push bx
    push word [map_sy]
    push ax
    call DrawTile

.next_col:
    add bx, TILE_SIZE
    inc dx
    dec cx
    jnz .col_loop

    inc di
    cmp di, LEVEL_H
    jge .rows_done
    jmp .row_loop

.rows_done:
    ; Bottom 8-pixel black strip (y = 192..199)
    xor ax, ax
    push ax
    mov ax, PLAY_H
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 8
    push ax
    xor ax, ax
    push ax
    call FillRect

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Helper: Simple white cloud at screen X = AX
DrawCloud:
    cmp ax, -40
    jl .done
    cmp ax, SCREEN_W
    jge .done
    push ax
    push bx
    push ax
    mov bx, 34
    push bx
    mov bx, 32
    push bx
    mov bx, 10
    push bx
    mov bx, COL_WHITE
    push bx
    call FillRect
    pop bx
    pop ax
.done:
    ret

; ============================================================================
; MODULE 7 & 8: HARDWARE INTERRUPTS (KEYBOARD INT 09h & TIMER INT 1Ch)
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : InstallInterrupts
; Purpose   : Saves old INT 09h and INT 1Ch vectors and installs custom ISRs
; Inputs    : None
; Outputs   : Custom ISRs active
; Registers : None changed
; ----------------------------------------------------------------------------
InstallInterrupts:
    push ax
    push bx
    push dx
    push es

    mov ax, 3509h
    int 21h
    mov [old_int09_off], bx
    mov [old_int09_seg], es

    mov ax, 351Ch
    int 21h
    mov [old_int1c_off], bx
    mov [old_int1c_seg], es

    cli
    mov ax, 2509h
    mov dx, isr_keyboard
    int 21h

    mov ax, 251Ch
    mov dx, isr_timer
    int 21h
    sti

    pop es
    pop dx
    pop bx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : RestoreInterrupts
; Purpose   : Restores original INT 09h and INT 1Ch vectors before DOS exit
; Inputs    : None
; Outputs   : BIOS/DOS handlers restored
; Registers : None changed
; ----------------------------------------------------------------------------
RestoreInterrupts:
    push ax
    push dx
    push ds

    cli
    mov dx, [cs:old_int09_off]
    mov ds, [cs:old_int09_seg]
    mov ax, 2509h
    int 21h

    mov dx, [cs:old_int1c_off]
    mov ds, [cs:old_int1c_seg]
    mov ax, 251Ch
    int 21h
    sti

    pop ds
    pop dx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : isr_keyboard (INT 09h Handler)
; Purpose   : Reads port 60h, ignores E0h arrow prefix, updates 128-byte
;             key_state (held) and key_edge (new press) tables, sends EOI.
; Inputs    : Hardware IRQ1
; Outputs   : key_state and key_edge updated
; Registers : All preserved
; ----------------------------------------------------------------------------
isr_keyboard:
    push ax
    push bx
    push ds

    push cs
    pop ds

    in al, 60h
    cmp al, 0E0h
    je .eoi

    xor bx, bx
    mov bl, al
    and bl, 7Fh

    test al, 80h
    jnz .released

    cmp byte [key_state + bx], 0
    jne .mark_down
    mov byte [key_edge + bx], 1
.mark_down:
    mov byte [key_state + bx], 1
    jmp .eoi

.released:
    mov byte [key_state + bx], 0

.eoi:
    mov al, 20h
    out 20h, al

    pop ds
    pop bx
    pop ax
    iret

; ----------------------------------------------------------------------------
; Name      : isr_timer (INT 1Ch Handler)
; Purpose   : Increments timer_ticks (~18.2 Hz) and chains to original INT 1Ch
; Inputs    : Hardware timer tick
; Outputs   : timer_ticks incremented
; Registers : All preserved
; ----------------------------------------------------------------------------
isr_timer:
    pushf
    inc word [cs:timer_ticks]
    popf
    jmp far [cs:old_int1c_off]

; ----------------------------------------------------------------------------
; Name      : WaitNextTick
; Purpose   : Waits until timer_ticks changes for consistent speed on any PC
; Inputs    : None
; Outputs   : last_tick synced
; Registers : None changed
; ----------------------------------------------------------------------------
WaitNextTick:
    push ax
    mov ax, [last_tick]
.wait:
    cmp ax, [timer_ticks]
    je .wait
    mov ax, [timer_ticks]
    mov [last_tick], ax
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : ConsumeKey
; Purpose   : Atomically reads and clears a key's single-press flag so no
;             keypress is ever lost between frames.
; Inputs    : [bp+4] = scan code
; Outputs   : AL = 1 if pressed since last check, else 0
; Registers : AX changed
; ----------------------------------------------------------------------------
ConsumeKey:
    push bp
    mov bp, sp
    push bx

    mov bx, [bp+4]
    xor ax, ax
    xchg al, [key_edge + bx]

    pop bx
    pop bp
    ret 2

; ----------------------------------------------------------------------------
; Name      : ClearKeyEdges
; Purpose   : Clears stale key-edge flags when changing game screens
; Inputs    : None
; Outputs   : key_edge zeroed
; Registers : None changed
; ----------------------------------------------------------------------------
ClearKeyEdges:
    push ax
    push cx
    push di
    push es

    push ds
    pop es
    mov di, key_edge
    xor ax, ax
    mov cx, 64
    cld
    rep stosw

    pop es
    pop di
    pop cx
    pop ax
    ret

; ============================================================================
; MODULE 13: SCORE, COINS, LIVES, HEALTH & HUD
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : AddScore
; Purpose   : Adds 16-bit points to 32-bit score (ADD/ADC), clamped at 999,999
; Inputs    : [bp+4] = points
; Outputs   : score_hi:score_lo updated
; Registers : None changed
; ----------------------------------------------------------------------------
AddScore:
    push bp
    mov bp, sp
    push ax

    mov ax, [bp+4]
    add [score_lo], ax
    adc word [score_hi], 0

    cmp word [score_hi], 000Fh
    jb .done
    ja .clamp
    cmp word [score_lo], 423Fh
    jbe .done
.clamp:
    mov word [score_hi], 000Fh
    mov word [score_lo], 423Fh

.done:
    pop ax
    pop bp
    ret 2

; ----------------------------------------------------------------------------
; Name      : AddCoin
; Purpose   : Increments coins; 100 coins resets to 0 and awards +1 life
; Inputs    : None
; Outputs   : coins and lives updated
; Registers : None changed
; ----------------------------------------------------------------------------
AddCoin:
    inc byte [coins]
    cmp byte [coins], 100
    jb .done
    mov byte [coins], 0
    call AddLife
.done:
    ret

; ----------------------------------------------------------------------------
; Name      : AddLife
; Purpose   : Adds 1 life up to MAX_LIVES (99)
; Inputs    : None
; Outputs   : lives updated
; Registers : None changed
; ----------------------------------------------------------------------------
AddLife:
    cmp byte [lives], MAX_LIVES
    jae .done
    inc byte [lives]
.done:
    ret

; ----------------------------------------------------------------------------
; Name      : DrawHUD
; Purpose   : Renders top 16-pixel HUD (SCORE, COINS, WORLD, TIME, LIVES, HP)
; Inputs    : None
; Outputs   : HUD drawn into frame buffer
; Registers : None changed
; ----------------------------------------------------------------------------
DrawHUD:
    push ax

    xor ax, ax
    push ax
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call FillRect

    mov ax, 4
    push ax
    xor ax, ax
    push ax
    mov ax, str_hud_labels
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawString

    ; SCORE (6 digits)
    mov ax, 4
    push ax
    mov ax, 8
    push ax
    push word [score_hi]
    push word [score_lo]
    mov ax, 6
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    ; COINS (xNN)
    mov ax, 68
    push ax
    mov ax, 8
    push ax
    mov ax, 'x'
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawChar

    mov ax, 76
    push ax
    mov ax, 8
    push ax
    xor ax, ax
    push ax
    mov al, [coins]
    push ax
    mov ax, 2
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    ; WORLD 1-1
    mov ax, 116
    push ax
    mov ax, 8
    push ax
    mov ax, str_world_num
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    ; TIME (3 digits)
    mov ax, 164
    push ax
    mov ax, 8
    push ax
    xor ax, ax
    push ax
    push word [game_time]
    mov ax, 3
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    ; LIVES (xNN)
    mov ax, 212
    push ax
    mov ax, 8
    push ax
    mov ax, 'x'
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawChar

    mov ax, 220
    push ax
    mov ax, 8
    push ax
    xor ax, ax
    push ax
    mov al, [lives]
    push ax
    mov ax, 2
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    ; HEALTH (2 hearts)
    mov ax, 268
    push ax
    mov ax, 8
    push ax
    mov ax, COL_RED
    push ax
    call DrawHeart

    mov ax, 280
    push ax
    mov ax, 8
    push ax
    cmp byte [mario_hp], 2
    je .h2_red
    mov ax, COL_DARKGRAY
    jmp .h2_draw
.h2_red:
    mov ax, COL_RED
.h2_draw:
    push ax
    call DrawHeart

    pop ax
    ret

; ============================================================================
; MODULE 6, 9, 10: PLAYER PHYSICS, COLLISION & CAMERA
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : CheckRectOverlap
; Purpose   : Rectangle overlap test for Mario, enemies, and items
; Inputs    : [bp+18]=x1,[bp+16]=y1,[bp+14]=w1,[bp+12]=h1,
;             [bp+10]=x2,[bp+8]=y2, [bp+6]=w2, [bp+4]=h2
; Outputs   : AL = 1 if overlapping, 0 otherwise
; Registers : AX changed
; ----------------------------------------------------------------------------
CheckRectOverlap:
    push bp
    mov bp, sp

    mov ax, [bp+10]
    add ax, [bp+6]
    cmp [bp+18], ax
    jge .no

    mov ax, [bp+18]
    add ax, [bp+14]
    cmp ax, [bp+10]
    jle .no

    mov ax, [bp+8]
    add ax, [bp+4]
    cmp [bp+16], ax
    jge .no

    mov ax, [bp+16]
    add ax, [bp+12]
    cmp ax, [bp+8]
    jle .no

    mov ax, 1
    jmp .done
.no:
    xor ax, ax
.done:
    pop bp
    ret 16

; ----------------------------------------------------------------------------
; Name      : UpdateMario
; Purpose   : Updates Mario speed, jump, gravity, tile collision, coins, pit
; Inputs    : None
; Outputs   : Mario position, velocity, and state updated
; Registers : None changed
; ----------------------------------------------------------------------------
UpdateMario:
    push ax
    push bx
    push cx
    push dx

    ; Walk vs Run speed cap (Left or Right Shift)
    mov bx, MAX_WALK_SPD
    mov al, [key_state + KEY_LSHIFT]
    or al, [key_state + KEY_RSHIFT]
    cmp al, 0
    je .cap_set
    mov bx, MAX_RUN_SPD
.cap_set:
    mov [temp_max_spd], bx

    ; Horizontal movement and friction
    mov al, [key_state + KEY_LEFT]
    mov ah, [key_state + KEY_RIGHT]
    cmp al, ah
    jne .not_fric
    jmp .friction
.not_fric:
    cmp ah, 1
    jne .go_left
    jmp .go_right

.go_left:
    mov byte [mario_dir], 0
    mov ax, [mario_vx]
    cmp ax, 0
    jg .brake_l
    sub ax, WALK_ACCEL
    jmp .clamp_l
.brake_l:
    sub ax, BRAKE_ACCEL
.clamp_l:
    mov bx, [temp_max_spd]
    neg bx
    cmp ax, bx
    jge .save_vx
    mov ax, bx
    jmp .save_vx

.go_right:
    mov byte [mario_dir], 1
    mov ax, [mario_vx]
    cmp ax, 0
    jl .brake_r
    add ax, WALK_ACCEL
    jmp .clamp_r
.brake_r:
    add ax, BRAKE_ACCEL
.clamp_r:
    mov bx, [temp_max_spd]
    cmp ax, bx
    jle .save_vx
    mov ax, bx
    jmp .save_vx

.friction:
    mov ax, [mario_vx]
    cmp ax, 0
    je .save_vx
    jl .fric_neg
    sub ax, FRICTION
    cmp ax, 0
    jge .save_vx
    xor ax, ax
    jmp .save_vx
.fric_neg:
    add ax, FRICTION
    cmp ax, 0
    jle .save_vx
    xor ax, ax

.save_vx:
    mov [mario_vx], ax

    ; Jump (ground only, consumed atomically so taps never miss)
    mov ax, KEY_SPACE
    push ax
    call ConsumeKey
    cmp al, 1
    jne .var_jump
    cmp byte [mario_on_ground], 1
    jne .var_jump
    mov word [mario_vy], JUMP_SPEED
    mov byte [mario_on_ground], 0

.var_jump:
    cmp byte [key_state + KEY_SPACE], 0
    jne .gravity
    mov ax, [mario_vy]
    cmp ax, JUMP_CUTOFF
    jge .gravity
    mov word [mario_vy], JUMP_CUTOFF

.gravity:
    mov ax, [mario_vy]
    add ax, GRAVITY
    cmp ax, MAX_FALL_SPD
    jle .save_vy
    mov ax, MAX_FALL_SPD
.save_vy:
    mov [mario_vy], ax

    ; --- Axis 1: Move Horizontally (8.8 fixed point) ---
    mov ax, [mario_vx]
    add [mario_x_frac], al
    mov al, ah
    cbw
    adc [mario_x_px], ax

    ; Clamp to left camera wall and right level end
    mov ax, [camera_x]
    cmp [mario_x_px], ax
    jge .chk_world_r
    mov [mario_x_px], ax
    mov byte [mario_x_frac], 0
    mov word [mario_vx], 0
.chk_world_r:
    mov ax, WORLD_W_PX - 16
    cmp [mario_x_px], ax
    jle .h_col
    mov [mario_x_px], ax
    mov byte [mario_x_frac], 0
    mov word [mario_vx], 0

.h_col:
    mov ax, [mario_vx]
    cmp ax, 0
    jne .h_nonzero
    jmp .vert_move
.h_nonzero:
    jl .h_left

    mov bx, [mario_x_px]
    add bx, 13
    call CheckMarioVertSpan
    cmp al, 0
    jne .h_hit_r
    jmp .vert_move
.h_hit_r:
    mov cl, 4
    shr bx, cl
    shl bx, cl
    sub bx, 14
    mov [mario_x_px], bx
    mov byte [mario_x_frac], 0
    mov word [mario_vx], 0
    jmp .vert_move

.h_left:
    mov bx, [mario_x_px]
    add bx, 2
    call CheckMarioVertSpan
    cmp al, 0
    je .vert_move
    mov cl, 4
    shr bx, cl
    inc bx
    shl bx, cl
    sub bx, 2
    mov [mario_x_px], bx
    mov byte [mario_x_frac], 0
    mov word [mario_vx], 0

    ; --- Axis 2: Move Vertically ---
.vert_move:
    mov ax, [mario_y_px]
    add ax, [mario_h]
    mov [mario_prev_feet], ax

    mov ax, [mario_vy]
    add [mario_y_frac], al
    mov al, ah
    cbw
    adc [mario_y_px], ax

    ; Stay below top HUD bar
    cmp word [mario_y_px], 16
    jge .hud_ok
    mov word [mario_y_px], 16
    mov byte [mario_y_frac], 0
    cmp word [mario_vy], 0
    jge .hud_ok
    mov word [mario_vy], 0
.hud_ok:

    mov byte [mario_on_ground], 0

    cmp word [mario_vy], 0
    jge .falling
    jmp .chk_ceil

.falling:
    ; Check feet left (x+2) and right (x+13)
    mov dx, [mario_y_px]
    add dx, [mario_h]
    dec dx

    mov bx, [mario_x_px]
    add bx, 2
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .land

    mov bx, [mario_x_px]
    add bx, 13
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .land
    jmp .special

.land:
    mov cl, 4
    shr dx, cl
    shl dx, cl
    sub dx, [mario_h]
    mov [mario_y_px], dx
    mov byte [mario_y_frac], 0
    mov word [mario_vy], 0
    mov byte [mario_on_ground], 1
    mov byte [stomp_chain], 0
    jmp .special

.chk_ceil:
    ; Rising: check head left (x+2) and right (x+13)
    mov dx, [mario_y_px]

    mov bx, [mario_x_px]
    add bx, 2
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .hit_head

    mov bx, [mario_x_px]
    add bx, 13
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .hit_head
    jmp .special

.hit_head:
    mov ax, dx
    mov cl, 4
    shr ax, cl                      ; hit tile row
    mov [temp_hit_row], ax
    mov bx, ax
    inc bx
    shl bx, cl
    mov [mario_y_px], bx
    mov byte [mario_y_frac], 0
    mov word [mario_vy], 0

    ; Trigger block above horizontal center of head (fallback to edge)
    mov bx, [mario_x_px]
    add bx, 8
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .trig

    mov bx, [mario_x_px]
    add bx, 2
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .trig

    mov bx, [mario_x_px]
    add bx, 13
.trig:
    mov cl, 4
    shr bx, cl
    push bx
    push word [temp_hit_row]
    call TriggerBlock

.special:
    call CheckMarioSpecialTiles

    ; Pit death check (y >= 192)
    cmp word [mario_y_px], PLAY_H
    jl .done
    mov ax, 1
    push ax
    call StartDeath

.done:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; Helper: Tests solid tiles along Mario's vertical edge at world X = BX
CheckMarioVertSpan:
    push dx
    mov dx, [mario_y_px]
    add dx, 2
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .hit

    cmp word [mario_h], 32
    jne .bot
    mov dx, [mario_y_px]
    add dx, 16
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .hit

.bot:
    mov dx, [mario_y_px]
    add dx, [mario_h]
    sub dx, 2
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
.hit:
    pop dx
    ret

; ----------------------------------------------------------------------------
; Name      : CheckMarioSpecialTiles
; Purpose   : Checks Mario hitbox for map coins (+200) and flag pole (win)
; Inputs    : None
; Outputs   : Collects coins or enters WIN SEQUENCE
; Registers : None changed
; ----------------------------------------------------------------------------
CheckMarioSpecialTiles:
    push ax
    push bx
    push dx

    mov dx, [mario_y_px]
    add dx, 2
    mov bx, [mario_x_px]
    add bx, 2
    call TestSpecialPoint
    mov bx, [mario_x_px]
    add bx, 13
    call TestSpecialPoint

    cmp word [mario_h], 32
    jne .bot
    mov dx, [mario_y_px]
    add dx, 16
    mov bx, [mario_x_px]
    add bx, 2
    call TestSpecialPoint
    mov bx, [mario_x_px]
    add bx, 13
    call TestSpecialPoint

.bot:
    mov dx, [mario_y_px]
    add dx, [mario_h]
    sub dx, 2
    mov bx, [mario_x_px]
    add bx, 2
    call TestSpecialPoint
    mov bx, [mario_x_px]
    add bx, 13
    call TestSpecialPoint

    pop dx
    pop bx
    pop ax
    ret

; Helper: Checks point (BX, DX) for coin or flag pole
TestSpecialPoint:
    push ax
    push bx
    push cx
    push dx

    push bx
    push dx
    call GetTile
    cmp al, TILE_COIN
    je .coin
    cmp al, TILE_FLAG
    je .flag
    jmp .done

.coin:
    mov cl, 4
    shr bx, cl
    shr dx, cl
    push bx
    push dx
    xor ax, ax
    push ax
    call SetTile
    mov ax, 200
    push ax
    call AddScore
    call AddCoin
    jmp .done

.flag:
    cmp byte [game_state], STATE_PLAYING
    jne .done
    call StartWinSequence

.done:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : UpdateCamera
; Purpose   : One-way right-scrolling camera rule (Section 5.3)
; Inputs    : None
; Outputs   : camera_x updated (0..640)
; Registers : None changed
; ----------------------------------------------------------------------------
UpdateCamera:
    push ax

    mov ax, [mario_x_px]
    sub ax, [camera_x]
    cmp ax, CAM_MID_X
    jle .done

    mov ax, [mario_x_px]
    sub ax, CAM_MID_X
    cmp ax, MAX_CAMERA_X
    jle .no_clamp
    mov ax, MAX_CAMERA_X
.no_clamp:
    cmp ax, [camera_x]
    jle .done
    mov [camera_x], ax

.done:
    pop ax
    ret

; ============================================================================
; MODULE 12: BLOCKS, COINS & MUSHROOM POWER-UP
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : TriggerBlock
; Purpose   : Handles head hits on bricks and "?" blocks (Section 5.9)
; Inputs    : [bp+6]=col, [bp+4]=row
; Outputs   : Updates level_work, score, coins, or spawns mushroom
; Registers : None changed
; ----------------------------------------------------------------------------
TriggerBlock:
    push bp
    mov bp, sp
    push ax
    push bx
    push cx
    push dx

    mov bx, [bp+6]
    mov dx, [bp+4]
    mov cl, 4
    shl bx, cl
    shl dx, cl
    push bx
    push dx
    call GetTile

    cmp al, TILE_BRICK
    je .brick
    cmp al, TILE_Q_COIN
    je .q_coin
    cmp al, TILE_Q_MUSH
    je .q_mush
    jmp .done

.brick:
    cmp byte [mario_hp], 2
    jne .done
    push word [bp+6]
    push word [bp+4]
    xor ax, ax
    push ax
    call SetTile
    mov ax, 50
    push ax
    call AddScore
    jmp .done

.q_coin:
    push word [bp+6]
    push word [bp+4]
    mov ax, TILE_EMPTY
    push ax
    call SetTile
    mov ax, 200
    push ax
    call AddScore
    call AddCoin
    jmp .done

.q_mush:
    push word [bp+6]
    push word [bp+4]
    mov ax, TILE_EMPTY
    push ax
    call SetTile
    mov byte [mush_active], 1
    mov [mush_x_px], bx
    mov byte [mush_x_frac], 0
    sub dx, TILE_SIZE
    mov [mush_y_px], dx
    mov byte [mush_y_frac], 0
    mov word [mush_vx], MUSH_SPD
    mov word [mush_vy], 0

.done:
    pop dx
    pop cx
    pop bx
    pop ax
    pop bp
    ret 4

; ----------------------------------------------------------------------------
; Name      : UpdateMushroom
; Purpose   : Moves mushroom with gravity, wall bounce, pit/left removal
; Inputs    : None
; Outputs   : Mushroom state updated
; Registers : None changed
; ----------------------------------------------------------------------------
UpdateMushroom:
    push ax
    push bx
    push cx
    push dx

    cmp byte [mush_active], 0
    jne .active
    jmp .done
.active:

    mov ax, [mush_vx]
    add [mush_x_frac], al
    mov al, ah
    cbw
    adc [mush_x_px], ax

    mov bx, [mush_x_px]
    cmp word [mush_vx], 0
    jl .chk_l
    add bx, 15
.chk_l:
    mov dx, [mush_y_px]
    add dx, 8
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    jne .vert
    neg word [mush_vx]

.vert:
    mov ax, [mush_vy]
    add ax, GRAVITY
    cmp ax, MAX_FALL_SPD
    jle .vy_ok
    mov ax, MAX_FALL_SPD
.vy_ok:
    mov [mush_vy], ax
    add [mush_y_frac], al
    mov al, ah
    cbw
    adc [mush_y_px], ax

    mov dx, [mush_y_px]
    add dx, 15
    mov bx, [mush_x_px]
    add bx, 8
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    jne .bounds
    mov cl, 4
    shr dx, cl
    shl dx, cl
    sub dx, 16
    mov [mush_y_px], dx
    mov byte [mush_y_frac], 0
    mov word [mush_vy], 0

.bounds:
    cmp word [mush_y_px], PLAY_H
    jge .remove
    mov ax, [mush_x_px]
    add ax, 32
    cmp ax, [camera_x]
    jl .remove
    jmp .done
.remove:
    mov byte [mush_active], 0

.done:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : CheckMarioMushroom
; Purpose   : Collects mushroom (+1000, Small->Super keeping feet fixed)
; Inputs    : None
; Outputs   : Mario powered up and score added
; Registers : None changed
; ----------------------------------------------------------------------------
CheckMarioMushroom:
    push ax

    cmp byte [mush_active], 0
    je .done

    mov ax, [mario_x_px]
    add ax, 2
    push ax
    push word [mario_y_px]
    mov ax, 12
    push ax
    push word [mario_h]
    push word [mush_x_px]
    push word [mush_y_px]
    mov ax, 16
    push ax
    push ax
    call CheckRectOverlap
    cmp al, 0
    je .done

    mov byte [mush_active], 0
    mov ax, 1000
    push ax
    call AddScore

    cmp byte [mario_hp], 2
    je .done
    mov byte [mario_hp], 2
    mov word [mario_h], 32
    sub word [mario_y_px], 16

.done:
    pop ax
    ret

; ============================================================================
; MODULE 11: ENEMIES (GOOMBA & KOOPA TROOPA WITH SHELLS)
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : ResetEnemies
; Purpose   : Restores enemy table from enemies_orig using REP MOVSB
; Inputs    : None
; Outputs   : enemies_work initialized
; Registers : None changed
; ----------------------------------------------------------------------------
ResetEnemies:
    push cx
    push si
    push di
    push es

    push ds
    pop es
    mov si, enemies_orig
    mov di, enemies_work
    mov cx, MAX_ENEMIES * ENEMY_REC_SIZE
    cld
    rep movsb

    pop es
    pop di
    pop si
    pop cx
    ret

; ----------------------------------------------------------------------------
; Name      : UpdateEnemies
; Purpose   : Updates enemy activation, movement, wall/ledge turns, shells
; Inputs    : None
; Outputs   : enemies_work updated
; Registers : None changed
; ----------------------------------------------------------------------------
UpdateEnemies:
    push ax
    push bx
    push cx
    push dx
    push si

    mov si, enemies_work
    mov cx, MAX_ENEMIES

.loop:
    cmp byte [si + EN_TYPE], 0
    jne .alive
    jmp .next
.alive:

    cmp word [si + EN_Y_PX], PLAY_H
    jl .chk_left
    jmp .remove
.chk_left:
    mov ax, [si + EN_X_PX]
    add ax, 32
    cmp ax, [camera_x]
    jge .chk_st
    jmp .remove

.chk_st:
    mov al, [si + EN_STATE]
    cmp al, 0
    jne .not_wait
    jmp .wait
.not_wait:
    cmp al, 2
    jne .not_flat
    jmp .flat
.not_flat:

    cmp word [si + EN_TIMER], 0
    je .move
    dec word [si + EN_TIMER]

.move:
    cmp al, 3                       ; stationary shell only falls
    jne .do_hmove
    jmp .grav
.do_hmove:

    mov ax, [si + EN_VX]
    add [si + EN_X_FRAC], al
    mov al, ah
    cbw
    adc [si + EN_X_PX], ax

    mov bx, [si + EN_X_PX]
    cmp word [si + EN_VX], 0
    jl .wl
    add bx, 15
.wl:
    mov dx, [si + EN_Y_PX]
    add dx, 8
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    jne .ledge

    neg word [si + EN_VX]
    xor byte [si + EN_DIR], 1
    jmp .grav

.ledge:
    ; Walking Koopa turns around at platform ledges
    cmp byte [si + EN_TYPE], 2
    jne .grav
    cmp byte [si + EN_STATE], 1
    jne .grav

    mov dx, [si + EN_Y_PX]
    add dx, 16
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .grav
    neg word [si + EN_VX]
    xor byte [si + EN_DIR], 1

.grav:
    mov ax, [si + EN_VY]
    add ax, GRAVITY
    cmp ax, MAX_FALL_SPD
    jle .vy_ok
    mov ax, MAX_FALL_SPD
.vy_ok:
    mov [si + EN_VY], ax
    add [si + EN_Y_FRAC], al
    mov al, ah
    cbw
    adc [si + EN_Y_PX], ax

    mov dx, [si + EN_Y_PX]
    add dx, 15
    mov bx, [si + EN_X_PX]
    add bx, 8
    push bx
    push dx
    call GetTile
    push ax
    call IsSolidTile
    cmp al, 1
    je .e_land
    jmp .next
.e_land:
    push cx
    mov cl, 4
    shr dx, cl
    shl dx, cl
    pop cx
    sub dx, 16
    mov [si + EN_Y_PX], dx
    mov byte [si + EN_Y_FRAC], 0
    mov word [si + EN_VY], 0
    jmp .next

.wait:
    mov ax, [camera_x]
    add ax, SCREEN_W + 16
    cmp [si + EN_X_PX], ax
    jle .do_act
    jmp .next
.do_act:
    mov byte [si + EN_STATE], 1
    mov byte [si + EN_DIR], 0
    cmp byte [si + EN_TYPE], 1
    je .goomba_go
    mov word [si + EN_VX], KOOPA_SPD_NEG
    jmp .next
.goomba_go:
    mov word [si + EN_VX], GOOMBA_SPD_NEG
    jmp .next

.flat:
    dec word [si + EN_TIMER]
    jz .remove
    jmp .next
.remove:
    mov byte [si + EN_TYPE], 0

.next:
    add si, ENEMY_REC_SIZE
    dec cx
    jz .done
    jmp .loop

.done:
    call ResolveEnemyVsEnemy

    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : ResolveEnemyVsEnemy
; Purpose   : Sliding shells defeat enemies (+500); walkers turn at each other
; Inputs    : None
; Outputs   : enemies_work and score updated
; Registers : None changed
; ----------------------------------------------------------------------------
ResolveEnemyVsEnemy:
    push ax
    push cx
    push dx
    push si
    push di

    mov si, enemies_work
    mov cx, MAX_ENEMIES
.outer:
    cmp byte [si + EN_TYPE], 0
    je .skip_o
    cmp byte [si + EN_STATE], 2
    je .skip_o
    cmp byte [si + EN_STATE], 0
    jne .o_ok
.skip_o:
    jmp .next_o
.o_ok:

    mov di, enemies_work
    mov dx, MAX_ENEMIES
.inner:
    cmp si, di
    jne .i1
    jmp .next_i
.i1:
    cmp byte [di + EN_TYPE], 0
    jne .i2
    jmp .next_i
.i2:
    cmp byte [di + EN_STATE], 2
    jne .i3
    jmp .next_i
.i3:
    cmp byte [di + EN_STATE], 0
    jne .i4
    jmp .next_i
.i4:

    push word [si + EN_X_PX]
    push word [si + EN_Y_PX]
    mov ax, 14
    push ax
    push ax
    push word [di + EN_X_PX]
    push word [di + EN_Y_PX]
    push ax
    push ax
    call CheckRectOverlap
    cmp al, 0
    jne .i_ov
    jmp .next_i
.i_ov:

    cmp byte [si + EN_STATE], 4
    jne .bump
    mov byte [di + EN_TYPE], 0
    mov ax, 500
    push ax
    call AddScore
    jmp .next_i

.bump:
    cmp byte [si + EN_STATE], 1
    jne .next_i
    cmp byte [di + EN_STATE], 1
    jne .next_i
    cmp si, di
    ja .next_i
    neg word [si + EN_VX]
    xor byte [si + EN_DIR], 1
    neg word [di + EN_VX]
    xor byte [di + EN_DIR], 1

.next_i:
    add di, ENEMY_REC_SIZE
    dec dx
    jz .next_o
    jmp .inner

.next_o:
    add si, ENEMY_REC_SIZE
    dec cx
    jz .done
    jmp .outer

.done:
    pop di
    pop si
    pop dx
    pop cx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : CheckMarioEnemies
; Purpose   : Resolves Mario vs enemies (kick shell +400, stomp chain, hurt)
; Inputs    : None
; Outputs   : Enemies, Mario health/state, and score updated
; Registers : None changed
; ----------------------------------------------------------------------------
CheckMarioEnemies:
    push ax
    push bx
    push cx
    push si

    mov si, enemies_work
    mov cx, MAX_ENEMIES

.loop:
    cmp byte [si + EN_TYPE], 0
    je .skip
    cmp byte [si + EN_STATE], 2
    je .skip
    cmp byte [si + EN_STATE], 0
    jne .test
.skip:
    jmp .next

.test:
    mov ax, [mario_x_px]
    add ax, 2
    push ax
    push word [mario_y_px]
    mov ax, 12
    push ax
    push word [mario_h]
    mov ax, [si + EN_X_PX]
    inc ax
    push ax
    mov ax, [si + EN_Y_PX]
    inc ax
    push ax
    mov ax, 14
    push ax
    push ax
    call CheckRectOverlap
    cmp al, 0
    jne .hit
    jmp .next
.hit:

    ; Stationary shell -> kick away (+400)
    cmp byte [si + EN_STATE], 3
    jne .stomp_chk
    cmp word [si + EN_TIMER], 0
    je .kick
    jmp .next
.kick:
    mov byte [si + EN_STATE], 4
    mov word [si + EN_TIMER], SHELL_GRACE
    mov ax, 400
    push ax
    call AddScore
    mov ax, [mario_x_px]
    cmp ax, [si + EN_X_PX]
    jle .kick_r
    mov word [si + EN_VX], SHELL_SPD_NEG
    mov byte [si + EN_DIR], 0
    jmp .next
.kick_r:
    mov word [si + EN_VX], SHELL_SPD
    mov byte [si + EN_DIR], 1
    jmp .next

.stomp_chk:
    cmp word [mario_vy], 0
    jg .chk_feet
    jmp .side
.chk_feet:
    mov ax, [si + EN_Y_PX]
    add ax, 8
    cmp [mario_prev_feet], ax
    jle .do_stomp
    jmp .side

.do_stomp:
    ; Stomp bounce (higher if Space held)
    cmp byte [key_state + KEY_SPACE], 0
    je .b_low
    mov word [mario_vy], STOMP_BOUNCE_HI
    jmp .b_score
.b_low:
    mov word [mario_vy], STOMP_BOUNCE

.b_score:
    xor bx, bx
    mov bl, [stomp_chain]
    cmp bl, 10
    jb .c_pts
    call AddLife
    jmp .c_inc
.c_pts:
    shl bx, 1
    push word [stomp_chain_tbl + bx]
    call AddScore
.c_inc:
    cmp byte [stomp_chain], 11
    jae .stomp_fx
    inc byte [stomp_chain]

.stomp_fx:
    cmp byte [si + EN_TYPE], 1
    je .flat_g
    mov byte [si + EN_STATE], 3
    mov word [si + EN_VX], 0
    mov word [si + EN_TIMER], SHELL_GRACE
    jmp .next
.flat_g:
    mov byte [si + EN_STATE], 2
    mov word [si + EN_VX], 0
    mov word [si + EN_TIMER], FLAT_TICKS
    jmp .next

.side:
    cmp byte [si + EN_STATE], 4
    jne .inv_chk
    cmp word [si + EN_TIMER], 0
    je .inv_chk
    jmp .next

.inv_chk:
    cmp word [invuln_timer], 0
    je .hurt
    jmp .next

.hurt:
    cmp byte [mario_hp], 2
    jne .die_small
    mov byte [mario_hp], 1
    mov word [mario_h], 16
    add word [mario_y_px], 16
    mov word [invuln_timer], INVULN_TICKS
    jmp .done

.die_small:
    xor ax, ax
    push ax
    call StartDeath
    jmp .done

.next:
    add si, ENEMY_REC_SIZE
    dec cx
    jz .done
    jmp .loop

.done:
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ============================================================================
; MODULE 14 & 15: RESET, DEATH, WIN & SCREEN STATE HANDLERS
; ============================================================================

; ----------------------------------------------------------------------------
; Name      : NewGame
; Purpose   : Resets score, coins, lives, and level
; Inputs    : None
; Outputs   : New game initialized
; Registers : None changed
; ----------------------------------------------------------------------------
NewGame:
    mov word [score_lo], 0
    mov word [score_hi], 0
    mov byte [coins], 0
    mov byte [lives], START_LIVES
    call ResetLevel
    ret

; ----------------------------------------------------------------------------
; Name      : ResetLevel
; Purpose   : Resets map, enemies, Mario, camera, clock (keeps score/coins)
; Inputs    : None
; Outputs   : Level ready
; Registers : None changed
; ----------------------------------------------------------------------------
ResetLevel:
    call ResetMap
    call ResetEnemies

    mov word [mario_x_px], 32
    mov byte [mario_x_frac], 0
    mov word [mario_y_px], 144
    mov byte [mario_y_frac], 0
    mov word [mario_vx], 0
    mov word [mario_vy], 0
    mov byte [mario_dir], 1
    mov byte [mario_on_ground], 1
    mov byte [mario_hp], 1
    mov word [mario_h], 16
    mov word [invuln_timer], 0
    mov byte [stomp_chain], 0

    mov word [camera_x], 0
    mov byte [mush_active], 0
    mov word [game_time], START_TIME
    mov byte [sec_ticks], 0
    call ClearKeyEdges
    ret

; ----------------------------------------------------------------------------
; Name      : StartDeath
; Purpose   : Enters DYING state (hop on enemy/time death, skip hop on pit)
; Inputs    : [bp+4] = 1 (pit) or 0 (enemy/time)
; Outputs   : game_state = STATE_DYING
; Registers : None changed
; ----------------------------------------------------------------------------
StartDeath:
    push bp
    mov bp, sp

    mov byte [game_state], STATE_DYING
    mov word [state_timer], DEATH_TICKS
    mov word [mario_vx], 0
    cmp word [bp+4], 1
    je .pit
    mov word [mario_vy], DEATH_HOP_SPD
    jmp .done
.pit:
    mov word [mario_vy], 0
.done:
    call ClearKeyEdges
    pop bp
    ret 2

; ----------------------------------------------------------------------------
; Name      : StartWinSequence
; Purpose   : Awards flag pole height score and starts slide/walk sequence
; Inputs    : None
; Outputs   : game_state = STATE_WINSEQ
; Registers : None changed
; ----------------------------------------------------------------------------
StartWinSequence:
    push ax
    push cx

    mov ax, [mario_y_px]
    add ax, [mario_h]
    dec ax
    mov cl, 4
    shr ax, cl

    cmp ax, 3
    jle .p5000
    cmp ax, 4
    je .p2000
    cmp ax, 5
    je .p800
    cmp ax, 7
    jle .p400
    mov ax, 100
    jmp .award
.p5000:
    mov ax, 5000
    jmp .award
.p2000:
    mov ax, 2000
    jmp .award
.p800:
    mov ax, 800
    jmp .award
.p400:
    mov ax, 400
.award:
    push ax
    call AddScore

    mov byte [game_state], STATE_WINSEQ
    mov byte [win_phase], 0
    mov word [mario_x_px], 56 * 16 - 4
    mov word [mario_vx], 0
    mov word [mario_vy], 0
    mov byte [mario_dir], 1
    call ClearKeyEdges

    pop cx
    pop ax
    ret

; ----------------------------------------------------------------------------
; Name      : RenderGameplay
; Purpose   : Draws sky, map, mushroom, enemies, Mario, and HUD into buffer
; Inputs    : None
; Outputs   : Frame ready in off-screen buffer
; Registers : None changed
; ----------------------------------------------------------------------------
RenderGameplay:
    push ax
    push bx
    push cx
    push si

    mov ax, COL_SKY
    push ax
    call ClearFrameBuffer

    call DrawMap

    ; Mushroom
    cmp byte [mush_active], 0
    je .enemies
    mov ax, [mush_x_px]
    sub ax, [camera_x]
    cmp ax, -16
    jl .enemies
    cmp ax, SCREEN_W
    jge .enemies
    push ax
    push word [mush_y_px]
    mov ax, spr_mushroom
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call DrawSprite

.enemies:
    mov si, enemies_work
    mov cx, MAX_ENEMIES
.e_loop:
    cmp byte [si + EN_TYPE], 0
    jne .e_c1
    jmp .e_next
.e_c1:
    mov ax, [si + EN_X_PX]
    sub ax, [camera_x]
    cmp ax, -16
    jge .e_c2
    jmp .e_next
.e_c2:
    cmp ax, SCREEN_W
    jl .e_c3
    jmp .e_next
.e_c3:

    cmp byte [si + EN_TYPE], 1
    jne .e_koopa
    cmp byte [si + EN_STATE], 2
    je .e_flat
    mov bx, spr_goomba
    jmp .e_draw
.e_flat:
    mov bx, spr_goomba_flat
    jmp .e_draw
.e_koopa:
    cmp byte [si + EN_STATE], 3
    jae .e_shell
    mov bx, spr_koopa
    jmp .e_draw
.e_shell:
    mov bx, spr_shell

.e_draw:
    push ax
    push word [si + EN_Y_PX]
    push bx
    mov ax, 16
    push ax
    xor ax, ax
    mov al, [si + EN_DIR]
    push ax
    call DrawSprite

.e_next:
    add si, ENEMY_REC_SIZE
    dec cx
    jz .mario
    jmp .e_loop

.mario:
    mov ax, [mario_x_px]
    sub ax, [camera_x]

    cmp byte [mario_hp], 2
    je .su_pose

    cmp byte [mario_on_ground], 0
    je .sm_j
    cmp word [mario_vx], 0
    je .sm_s
    mov bx, spr_mario_sm_run
    jmp .m_flags
.sm_j:
    mov bx, spr_mario_sm_jump
    jmp .m_flags
.sm_s:
    mov bx, spr_mario_sm_stand
    jmp .m_flags

.su_pose:
    cmp byte [mario_on_ground], 0
    je .su_j
    cmp word [mario_vx], 0
    je .su_s
    mov bx, spr_mario_su_run
    jmp .m_flags
.su_j:
    mov bx, spr_mario_su_jump
    jmp .m_flags
.su_s:
    mov bx, spr_mario_su_stand

.m_flags:
    xor cx, cx
    cmp byte [mario_dir], 0
    jne .m_blink
    or cx, 1
.m_blink:
    cmp word [invuln_timer], 0
    je .m_draw
    or cx, 2
.m_draw:
    push ax
    push word [mario_y_px]
    push bx
    push word [mario_h]
    push cx
    call DrawSprite

    call DrawHUD

    pop si
    pop cx
    pop bx
    pop ax
    ret

; ----------------------------------------------------------------------------
; STATE 0: TITLE SCREEN
; ----------------------------------------------------------------------------
StateTitle:
    mov ax, KEY_UP
    push ax
    call ConsumeKey
    cmp al, 1
    jne .chk_dn
    mov byte [menu_choice], 0
.chk_dn:
    mov ax, KEY_DOWN
    push ax
    call ConsumeKey
    cmp al, 1
    jne .chk_esc
    mov byte [menu_choice], 1
.chk_esc:
    mov ax, KEY_ESC
    push ax
    call ConsumeKey
    cmp al, 1
    jne .chk_ent
    mov byte [game_state], STATE_EXIT
    ret
.chk_ent:
    mov ax, KEY_ENTER
    push ax
    call ConsumeKey
    cmp al, 1
    jne .draw
    cmp byte [menu_choice], 1
    je .do_exit
    call NewGame
    mov byte [game_state], STATE_PLAYING
    ret
.do_exit:
    mov byte [game_state], STATE_EXIT
    ret

.draw:
    mov ax, COL_SKY
    push ax
    call ClearFrameBuffer

    ; Brick top/bottom borders
    xor ax, ax
    push ax
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 16
    push ax
    mov ax, COL_BRICK
    push ax
    call FillRect

    xor ax, ax
    push ax
    mov ax, 184
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 16
    push ax
    mov ax, COL_BRICK
    push ax
    call FillRect

    ; Ground
    xor ax, ax
    push ax
    mov ax, 168
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 16
    push ax
    mov ax, COL_BROWN
    push ax
    call FillRect
    xor ax, ax
    push ax
    mov ax, 168
    push ax
    mov ax, SCREEN_W
    push ax
    mov ax, 4
    push ax
    mov ax, COL_GREEN
    push ax
    call FillRect

    ; Title text
    mov ax, 116
    push ax
    mov ax, 38
    push ax
    mov ax, str_title_1
    push ax
    mov ax, COL_RED
    push ax
    call DrawString

    mov ax, 136
    push ax
    mov ax, 54
    push ax
    mov ax, str_title_2
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    ; Menu box
    mov ax, 88
    push ax
    mov ax, 86
    push ax
    mov ax, 144
    push ax
    mov ax, 54
    push ax
    mov ax, COL_WHITE
    push ax
    call FillRect
    mov ax, 90
    push ax
    mov ax, 88
    push ax
    mov ax, 140
    push ax
    mov ax, 50
    push ax
    mov ax, COL_BLACK
    push ax
    call FillRect

    ; START GAME option
    mov bx, COL_WHITE
    cmp byte [menu_choice], 0
    jne .opt1
    mov ax, 102
    push ax
    mov ax, 98
    push ax
    mov ax, '>'
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawChar
    mov bx, COL_YELLOW
.opt1:
    mov ax, 118
    push ax
    mov ax, 98
    push ax
    mov ax, str_opt_start
    push ax
    push bx
    call DrawString

    ; EXIT option
    mov bx, COL_WHITE
    cmp byte [menu_choice], 1
    jne .opt2
    mov ax, 102
    push ax
    mov ax, 118
    push ax
    mov ax, '>'
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawChar
    mov bx, COL_YELLOW
.opt2:
    mov ax, 118
    push ax
    mov ax, 118
    push ax
    mov ax, str_opt_exit
    push ax
    push bx
    call DrawString

    ; Mario & Goomba decoration
    mov ax, 40
    push ax
    mov ax, 152
    push ax
    mov ax, spr_mario_sm_stand
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call DrawSprite

    mov ax, 260
    push ax
    mov ax, 152
    push ax
    mov ax, spr_goomba
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call DrawSprite

    mov ax, 84
    push ax
    mov ax, 174
    push ax
    mov ax, str_team_footer
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    call CopyFrameBuffer
    ret

; ----------------------------------------------------------------------------
; STATE 1: PLAYING (Section 5.13 Frame Order)
; ----------------------------------------------------------------------------
StatePlaying:
    mov ax, KEY_P
    push ax
    call ConsumeKey
    cmp al, 1
    jne .chk_esc
    mov byte [game_state], STATE_PAUSED
    ret
.chk_esc:
    mov ax, KEY_ESC
    push ax
    call ConsumeKey
    cmp al, 1
    jne .step_mario
    mov byte [game_state], STATE_TITLE
    call ClearKeyEdges
    ret

.step_mario:
    call UpdateMario
    cmp byte [game_state], STATE_PLAYING
    je .step_ent
    jmp .render

.step_ent:
    call UpdateEnemies
    call UpdateMushroom
    call CheckMarioMushroom
    call CheckMarioEnemies
    cmp byte [game_state], STATE_PLAYING
    je .step_time
    jmp .render

.step_time:
    cmp word [invuln_timer], 0
    je .clock
    dec word [invuln_timer]
.clock:
    inc byte [sec_ticks]
    cmp byte [sec_ticks], TICKS_PER_SEC
    jb .cam
    mov byte [sec_ticks], 0
    cmp word [game_time], 0
    je .time_up
    dec word [game_time]
    cmp word [game_time], 0
    jne .cam
.time_up:
    xor ax, ax
    push ax
    call StartDeath
    jmp .render

.cam:
    call UpdateCamera

.render:
    call RenderGameplay
    call CopyFrameBuffer
    ret

; ----------------------------------------------------------------------------
; STATE 2: PAUSED
; ----------------------------------------------------------------------------
StatePaused:
    mov ax, KEY_P
    push ax
    call ConsumeKey
    cmp al, 1
    jne .chk_esc
    mov byte [game_state], STATE_PLAYING
    call ClearKeyEdges
    ret
.chk_esc:
    mov ax, KEY_ESC
    push ax
    call ConsumeKey
    cmp al, 1
    jne .draw
    mov byte [game_state], STATE_TITLE
    call ClearKeyEdges
    ret

.draw:
    call RenderGameplay

    mov ax, 76
    push ax
    mov ax, 72
    push ax
    mov ax, 168
    push ax
    mov ax, 52
    push ax
    mov ax, COL_WHITE
    push ax
    call FillRect
    mov ax, 78
    push ax
    mov ax, 74
    push ax
    mov ax, 164
    push ax
    mov ax, 48
    push ax
    mov ax, COL_BLACK
    push ax
    call FillRect

    mov ax, 136
    push ax
    mov ax, 84
    push ax
    mov ax, str_paused
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawString

    mov ax, 84
    push ax
    mov ax, 104
    push ax
    mov ax, str_pause_hint
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    call CopyFrameBuffer
    ret

; ----------------------------------------------------------------------------
; STATE 3: DYING ANIMATION
; ----------------------------------------------------------------------------
StateDying:
    mov ax, [mario_vy]
    add ax, GRAVITY
    cmp ax, MAX_FALL_SPD
    jle .vy_ok
    mov ax, MAX_FALL_SPD
.vy_ok:
    mov [mario_vy], ax
    add [mario_y_frac], al
    mov al, ah
    cbw
    adc [mario_y_px], ax

    mov byte [mario_on_ground], 0

    call RenderGameplay
    call CopyFrameBuffer

    cmp word [state_timer], 0
    je .chk_off
    dec word [state_timer]
    ret

.chk_off:
    cmp word [mario_y_px], SCREEN_H
    jl .wait

    dec byte [lives]
    call ClearKeyEdges
    cmp byte [lives], 0
    je .over
    mov byte [game_state], STATE_LIFELOST
    mov word [state_timer], LIFELOST_TICKS
    ret
.over:
    mov byte [game_state], STATE_GAMEOVER
.wait:
    ret

; ----------------------------------------------------------------------------
; STATE 4: LIFE-LOST SCREEN
; ----------------------------------------------------------------------------
StateLifeLost:
    xor ax, ax
    push ax
    call ClearFrameBuffer

    mov ax, 124
    push ax
    mov ax, 56
    push ax
    mov ax, str_world_hdr
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    mov ax, 116
    push ax
    mov ax, 92
    push ax
    mov ax, spr_mario_sm_stand
    push ax
    mov ax, 16
    push ax
    xor ax, ax
    push ax
    call DrawSprite

    mov ax, 148
    push ax
    mov ax, 96
    push ax
    mov ax, 'x'
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawChar

    mov ax, 164
    push ax
    mov ax, 96
    push ax
    xor ax, ax
    push ax
    mov al, [lives]
    push ax
    mov ax, 2
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    mov ax, 120
    push ax
    mov ax, 132
    push ax
    mov ax, str_lives_left
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawString

    call CopyFrameBuffer

    dec word [state_timer]
    jnz .wait
    call ResetLevel
    mov byte [game_state], STATE_PLAYING
.wait:
    ret

; ----------------------------------------------------------------------------
; STATE 5: WIN SEQUENCE
; ----------------------------------------------------------------------------
StateWinSeq:
    cmp byte [win_phase], 0
    jne .walk

    add word [mario_y_px], 3
    mov ax, [mario_y_px]
    add ax, [mario_h]
    cmp ax, 160
    jl .draw
    mov ax, 160
    sub ax, [mario_h]
    mov [mario_y_px], ax
    mov byte [mario_on_ground], 1
    mov byte [win_phase], 1
    mov word [state_timer], 20
    jmp .draw

.walk:
    mov word [mario_vx], 0100h
    add word [mario_x_px], 2
    dec word [state_timer]
    jnz .draw

    mov ax, [game_time]
    mov bx, 50
    mul bx
    mov [time_bonus], ax
    push ax
    call AddScore

    call ClearKeyEdges
    mov byte [game_state], STATE_COMPLETE
    ret

.draw:
    call RenderGameplay
    call CopyFrameBuffer
    ret

; ----------------------------------------------------------------------------
; STATE 6: LEVEL COMPLETE SCREEN
; ----------------------------------------------------------------------------
StateComplete:
    mov ax, KEY_ENTER
    push ax
    call ConsumeKey
    cmp al, 1
    jne .draw
    mov byte [game_state], STATE_TITLE
    call ClearKeyEdges
    ret

.draw:
    mov ax, COL_DARKBLUE
    push ax
    call ClearFrameBuffer

    mov ax, 16
    push ax
    mov ax, 16
    push ax
    mov ax, 288
    push ax
    mov ax, 168
    push ax
    mov ax, COL_YELLOW
    push ax
    call FillRect
    mov ax, 20
    push ax
    mov ax, 20
    push ax
    mov ax, 280
    push ax
    mov ax, 160
    push ax
    mov ax, COL_DARKBLUE
    push ax
    call FillRect

    mov ax, 100
    push ax
    mov ax, 36
    push ax
    mov ax, str_lvl_comp
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawString

    mov ax, 60
    push ax
    mov ax, 72
    push ax
    mov ax, str_lbl_coins
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString
    mov ax, 172
    push ax
    mov ax, 72
    push ax
    xor ax, ax
    push ax
    mov al, [coins]
    push ax
    mov ax, 2
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    mov ax, 60
    push ax
    mov ax, 92
    push ax
    mov ax, str_lbl_time
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString
    mov ax, 172
    push ax
    mov ax, 92
    push ax
    xor ax, ax
    push ax
    push word [game_time]
    mov ax, 3
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawNumber32

    mov ax, 60
    push ax
    mov ax, 112
    push ax
    mov ax, str_lbl_bonus
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString
    mov ax, 172
    push ax
    mov ax, 112
    push ax
    xor ax, ax
    push ax
    push word [time_bonus]
    mov ax, 5
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawNumber32

    mov ax, 60
    push ax
    mov ax, 132
    push ax
    mov ax, str_lbl_final
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString
    mov ax, 172
    push ax
    mov ax, 132
    push ax
    push word [score_hi]
    push word [score_lo]
    mov ax, 6
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawNumber32

    mov ax, 68
    push ax
    mov ax, 160
    push ax
    mov ax, str_press_enter
    push ax
    mov ax, COL_GREEN
    push ax
    call DrawString

    call CopyFrameBuffer
    ret

; ----------------------------------------------------------------------------
; STATE 7: GAME OVER SCREEN
; ----------------------------------------------------------------------------
StateGameOver:
    mov ax, KEY_ENTER
    push ax
    call ConsumeKey
    cmp al, 1
    jne .draw
    mov byte [game_state], STATE_TITLE
    call ClearKeyEdges
    ret

.draw:
    xor ax, ax
    push ax
    call ClearFrameBuffer

    mov ax, 24
    push ax
    mov ax, 24
    push ax
    mov ax, 272
    push ax
    mov ax, 152
    push ax
    mov ax, COL_RED
    push ax
    call FillRect
    mov ax, 28
    push ax
    mov ax, 28
    push ax
    mov ax, 264
    push ax
    mov ax, 144
    push ax
    xor ax, ax
    push ax
    call FillRect

    mov ax, 124
    push ax
    mov ax, 56
    push ax
    mov ax, str_game_over
    push ax
    mov ax, COL_RED
    push ax
    call DrawString

    mov ax, 76
    push ax
    mov ax, 92
    push ax
    mov ax, str_lbl_final
    push ax
    mov ax, COL_WHITE
    push ax
    call DrawString

    mov ax, 180
    push ax
    mov ax, 92
    push ax
    push word [score_hi]
    push word [score_lo]
    mov ax, 6
    push ax
    mov ax, COL_YELLOW
    push ax
    call DrawNumber32

    mov ax, 68
    push ax
    mov ax, 140
    push ax
    mov ax, str_press_enter
    push ax
    mov ax, COL_GREEN
    push ax
    call DrawString

    call CopyFrameBuffer
    ret

; ============================================================================
; DATA SECTION: JUMP TABLES, VARIABLES, LEVEL MAP & SPRITES
; ============================================================================

state_jump_table:
    dw StateTitle
    dw StatePlaying
    dw StatePaused
    dw StateDying
    dw StateLifeLost
    dw StateWinSeq
    dw StateComplete
    dw StateGameOver

tile_jump_table:
    dw DrawTile_Done                ; 0  Sky
    dw DrawTile_Ground              ; 1  Ground
    dw DrawTile_Brick               ; 2  Brick
    dw DrawTile_QBlock              ; 3  ? Coin
    dw DrawTile_QBlock              ; 4  ? Mushroom
    dw DrawTile_Empty               ; 5  Empty block
    dw DrawTile_PipeTL              ; 6  Pipe top-left
    dw DrawTile_PipeTR              ; 7  Pipe top-right
    dw DrawTile_PipeBL              ; 8  Pipe body-left
    dw DrawTile_PipeBR              ; 9  Pipe body-right
    dw DrawTile_Stair               ; 10 Stair
    dw DrawTile_Coin                ; 11 Coin
    dw DrawTile_Flag                ; 12 Flag pole

stomp_chain_tbl:
    dw 100, 200, 400, 500, 800, 1000, 2000, 4000, 5000, 8000

str_title_1     db "SUPER MARIO", 0
str_title_2     db "ENGINE", 0
str_opt_start   db "START GAME", 0
str_opt_exit    db "EXIT", 0
str_team_footer db "EL2003 COAL PROJECT", 0
str_hud_labels  db "SCORE   COINS WORLD TIME  LIVES HEALTH", 0
str_world_num   db "1-1", 0
str_world_hdr   db "WORLD 1-1", 0
str_lives_left  db "LIVES LEFT", 0
str_paused      db "PAUSED", 0
str_pause_hint  db "P:Resume  ESC:Title", 0
str_lvl_comp    db "LEVEL COMPLETE!", 0
str_game_over   db "GAME OVER", 0
str_lbl_coins   db "COINS      :", 0
str_lbl_time    db "TIME LEFT  :", 0
str_lbl_bonus   db "TIME BONUS :", 0
str_lbl_final   db "FINAL SCORE:", 0
str_press_enter db "Press ENTER to continue", 0

; Hardware & Buffer Variables
fb_seg          dw 0
fb_allocated    db 0
font_seg        dw 0
font_off        dw 0
old_int09_off   dw 0
old_int09_seg   dw 0
old_int1c_off   dw 0
old_int1c_seg   dw 0
timer_ticks     dw 0
last_tick       dw 0
key_state       times 128 db 0
key_edge        times 128 db 0

; Game State & Score Variables
game_state      db STATE_TITLE
menu_choice     db 0
win_phase       db 0
state_timer     dw 0
score_lo        dw 0
score_hi        dw 0
time_bonus      dw 0
coins           db 0
lives           db START_LIVES
game_time       dw START_TIME
sec_ticks       db 0
camera_x        dw 0

; Hero Variables
mario_x_px      dw 32
mario_x_frac    db 0
mario_y_px      dw 144
mario_y_frac    db 0
mario_vx        dw 0
mario_vy        dw 0
mario_prev_feet dw 160
mario_h         dw 16
mario_hp        db 1
mario_dir       db 1
mario_on_ground db 1
invuln_timer    dw 0
stomp_chain     db 0

; Mushroom Variables
mush_active     db 0
mush_x_px       dw 0
mush_x_frac     db 0
mush_y_px       dw 0
mush_y_frac     db 0
mush_vx         dw 0
mush_vy         dw 0

; Scratch Variables
map_sx          dw 0
map_sy          dw 0
map_row_off     dw 0
spr_y           dw 0
spr_start       dw 0
spr_step        dw 0
temp_max_spd    dw 0
temp_hit_row    dw 0

; ----------------------------------------------------------------------------
; ENEMY TABLE (4 Goombas + 2 Koopas = 6 active, 2 empty slots)
; ----------------------------------------------------------------------------
enemies_orig:
    ; Goomba at col 12
    db 1, 0
    dw 12*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    ; Goomba at col 18
    db 1, 0
    dw 18*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    ; Goomba at col 20
    db 1, 0
    dw 20*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    ; Koopa at col 30
    db 2, 0
    dw 30*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    ; Koopa at col 44 (kick shell into Goomba at col 48)
    db 2, 0
    dw 44*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    ; Goomba at col 48
    db 1, 0
    dw 48*16
    db 0, 0
    dw 9*16, 0, 0, 0
    db 0, 0
    times 2 * ENEMY_REC_SIZE db 0

enemies_work:
    times MAX_ENEMIES * ENEMY_REC_SIZE db 0

; ----------------------------------------------------------------------------
; LEVEL MAP (60x12 = 720 bytes, meets all Section 5.15 minimums)
; ----------------------------------------------------------------------------
level_orig:
; Row 0 (HUD) & Row 1 (Sky)
times 60 db 0
times 60 db 0
; Row 2 & Row 3 (Flag pole col 56)
times 56 db 0
db 12, 0, 0, 0
times 56 db 0
db 12, 0, 0, 0
; Row 4 (Coins over Pit 1 + Flag)
times 22 db 0
db 11, 11, 11
times 31 db 0
db 12, 0, 0, 0
; Row 5 (Coins over Pit 2 + Flag)
times 39 db 0
db 11, 11, 11
times 14 db 0
db 12, 0, 0, 0
; Row 6 (? Blocks, Bricks, Stair top col 53, Flag col 56)
db 0,0,0,0,0,0,0,0,0,0, 4, 0,0,0, 2,2,2,3,2,3
db 0,0,0,0,0,0,0,0,0,0, 2,3,2, 0,0,0,0,0,0,0
db 0,0,0,0,0, 2,4,2,2, 0, 0,0,0,10, 0,0,12, 0,0,0
; Row 7 (3-tile Pipe top cols 34..35, Stairs, Flag)
db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0
db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0, 6,7, 0,0,0,0
db 0,0,0,0,0,0,0,0,0,0, 0,0,10,10, 0,0,12, 0,0,0
; Row 8 (Coins, 2-tile Pipe top cols 27..28, Pipe 2 body, Stairs, Flag)
db 0,0,0,0,0,0, 11,11, 0,0, 0,0,0,0,0,0,0,0,0,0
db 0,0,0,0,0,0,0, 6,7, 0, 11,11,11, 0, 8,9, 0,0,0,0
db 0,0,0,0,0,0,0,0,0,0, 0,10,10,10, 0,0,12, 0,0,0
; Row 9 (Pipes body, Coins, Stairs cols 50..53, Flag base col 56)
db 0,0,0,0,0,0,0,0,0,0, 0,0,0,0,0,0,0,0,0,0
db 0,0,0,0,0,0,0, 8,9, 0, 0,0,0,0, 8,9, 0,0,0,0
db 0,0, 11,11, 0,0,0,0,0,0, 10,10,10,10, 0,0,10, 0,0,0
; Row 10 & Row 11 (Ground with Pit 1 cols 22..23 & Pit 2 cols 39..41)
db 1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1
db 1,1, 0,0, 1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1, 0
db 0,0, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1
db 1,1,1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1
db 1,1, 0,0, 1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1, 0
db 0,0, 1,1,1,1,1,1,1,1, 1,1,1,1,1,1,1,1,1,1

level_work:
    times LEVEL_SIZE db 0

; ----------------------------------------------------------------------------
; SPRITE BITMAPS (Color 0 = Transparent)
; ----------------------------------------------------------------------------
spr_heart_bits:
    db 66h, 0FFh, 0FFh, 0FFh, 7Eh, 3Ch, 18h, 00h

%define _ 0
%define R COL_RED
%define B COL_BLUE
%define S COL_SKIN
%define N COL_BROWN
%define Y COL_YELLOW
%define W COL_WHITE
%define K COL_BLACK
%define G COL_GREEN
%define D COL_DARKGREEN

spr_mario_sm_stand:
    db _,_,_,_,R,R,R,R,R,R,_,_,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,_,_,_
    db _,_,_,N,N,N,S,S,K,S,_,_,_,_,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,_,_,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,S,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,_,R,R,B,R,R,R,_,_,_,_,_,_,_
    db _,_,R,R,R,B,R,R,B,R,R,R,_,_,_,_
    db _,R,R,R,R,B,B,B,B,R,R,R,R,_,_,_
    db _,S,S,R,B,Y,B,B,Y,B,R,S,S,_,_,_
    db _,S,S,S,B,B,B,B,B,B,S,S,S,_,_,_
    db _,_,S,S,B,B,B,B,B,B,S,S,_,_,_,_
    db _,_,_,_,B,B,_,_,B,B,_,_,_,_,_,_
    db _,_,_,N,N,N,_,_,N,N,N,_,_,_,_,_
    db _,_,N,N,N,N,_,_,N,N,N,N,_,_,_,_

spr_mario_sm_run:
    db _,_,_,_,R,R,R,R,R,R,_,_,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,_,_,_
    db _,_,_,N,N,N,S,S,K,S,_,_,_,_,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,_,_,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,S,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,R,R,R,B,R,R,R,R,_,_,_,_,_,_
    db _,R,R,R,R,B,R,R,B,R,S,S,_,_,_,_
    db _,S,S,R,B,B,B,B,B,B,S,S,_,_,_,_
    db _,_,_,_,B,Y,B,B,Y,B,_,_,_,_,_,_
    db _,_,_,B,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,B,B,B,_,_,_,_,B,B,B,_,_,_,_
    db _,_,N,N,N,_,_,_,_,_,N,N,N,_,_,_
    db _,N,N,N,_,_,_,_,_,_,_,N,N,N,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mario_sm_jump:
    db _,_,_,_,R,R,R,R,R,R,_,_,_,S,S,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,S,S,_
    db _,_,_,N,N,N,S,S,K,S,_,_,R,R,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,R,R,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,R,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,R,R,R,B,R,R,R,B,R,R,_,_,_,_
    db _,S,S,R,R,B,B,B,B,B,R,_,_,_,_,_
    db _,S,S,_,B,Y,B,B,Y,B,_,_,_,_,_,_
    db _,_,_,B,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,B,B,B,_,_,_,_,B,B,N,_,_,_,_
    db _,_,N,N,_,_,_,_,_,_,N,N,N,_,_,_
    db _,N,N,N,_,_,_,_,_,_,_,N,N,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mario_su_stand:
    db _,_,_,_,R,R,R,R,R,R,R,_,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,_,_,_
    db _,_,_,N,N,N,S,S,K,S,S,_,_,_,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,_,_,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,S,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,S,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,_,R,R,B,R,R,R,B,R,_,_,_,_,_
    db _,_,R,R,R,B,R,R,R,B,R,R,_,_,_,_
    db _,_,R,R,R,B,R,R,R,B,R,R,_,_,_,_
    db _,R,R,R,R,B,B,B,B,B,R,R,R,_,_,_
    db _,R,R,R,R,B,Y,B,B,Y,B,R,R,_,_,_
    db _,R,R,R,B,B,B,B,B,B,B,R,R,_,_,_
    db _,S,S,R,B,B,B,B,B,B,B,R,S,S,_,_
    db _,S,S,S,B,B,B,B,B,B,B,S,S,S,_,_
    db _,S,S,_,B,B,B,B,B,B,B,_,S,S,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,_,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,_,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,_,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,_,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,_,_,_,B,B,_,_,_,_,_
    db _,_,_,_,B,B,_,_,_,B,B,_,_,_,_,_
    db _,_,_,_,B,B,_,_,_,B,B,_,_,_,_,_
    db _,_,_,N,N,N,_,_,_,N,N,N,_,_,_,_
    db _,_,N,N,N,N,_,_,_,N,N,N,N,_,_,_
    db _,_,N,N,N,N,_,_,_,N,N,N,N,_,_,_
    db _,_,N,N,N,N,_,_,_,N,N,N,N,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mario_su_run:
    db _,_,_,_,R,R,R,R,R,R,R,_,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,_,_,_,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,_,_,_
    db _,_,_,N,N,N,S,S,K,S,S,_,_,_,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,_,_,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,S,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,S,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,R,R,R,B,R,R,R,B,R,_,_,_,_,_
    db _,R,R,R,R,B,R,R,R,B,R,R,_,_,_,_
    db _,S,S,R,R,B,B,B,B,B,R,S,S,_,_,_
    db _,S,S,_,B,B,Y,B,B,Y,B,S,S,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,B,B,B,B,B,B,B,B,B,_,_,_,_
    db _,_,_,B,B,B,B,_,B,B,B,B,_,_,_,_
    db _,_,B,B,B,B,_,_,_,B,B,B,B,_,_,_
    db _,_,B,B,B,_,_,_,_,_,B,B,B,_,_,_
    db _,_,B,B,B,_,_,_,_,_,B,B,B,_,_,_
    db _,_,B,B,_,_,_,_,_,_,_,B,B,_,_,_
    db _,_,B,B,_,_,_,_,_,_,_,B,B,_,_,_
    db _,_,N,N,N,_,_,_,_,_,_,N,N,N,_,_
    db _,N,N,N,N,_,_,_,_,_,_,N,N,N,_,_
    db _,N,N,N,_,_,_,_,_,_,_,_,N,N,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mario_su_jump:
    db _,_,_,_,R,R,R,R,R,R,R,_,_,S,S,_
    db _,_,_,R,R,R,R,R,R,R,R,R,_,S,S,_
    db _,_,_,R,R,R,R,R,R,R,R,R,R,R,R,_
    db _,_,_,N,N,N,S,S,K,S,S,_,R,R,_,_
    db _,_,N,S,N,S,S,S,K,S,S,S,R,R,_,_
    db _,_,N,S,N,N,S,S,S,K,S,S,R,_,_,_
    db _,_,N,N,S,S,S,S,K,K,K,K,R,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,_,_,_,_,_
    db _,_,R,R,R,B,R,R,R,B,R,R,_,_,_,_
    db _,R,R,R,R,B,R,R,R,B,R,_,_,_,_,_
    db _,S,S,R,B,B,B,B,B,B,R,_,_,_,_,_
    db _,S,S,_,B,B,Y,B,B,Y,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,_,B,B,B,B,B,B,B,_,_,_,_,_
    db _,_,_,B,B,B,B,B,B,B,B,B,_,_,_,_
    db _,_,B,B,B,B,_,_,_,B,B,B,B,_,_,_
    db _,_,B,B,B,_,_,_,_,_,B,B,B,_,_,_
    db _,_,B,B,_,_,_,_,_,_,_,B,B,N,_,_
    db _,_,N,N,_,_,_,_,_,_,_,N,N,N,_,_
    db _,N,N,N,_,_,_,_,_,_,_,_,N,N,_,_
    db _,N,N,N,_,_,_,_,_,_,_,_,N,N,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_goomba:
    db _,_,_,_,_,_,N,N,N,N,_,_,_,_,_,_
    db _,_,_,_,_,N,N,N,N,N,N,_,_,_,_,_
    db _,_,_,_,N,N,N,N,N,N,N,N,_,_,_,_
    db _,_,_,N,N,N,N,N,N,N,N,N,N,_,_,_
    db _,_,N,N,K,K,N,N,N,N,K,K,N,N,_,_
    db _,_,N,N,W,K,N,N,N,N,K,W,N,N,_,_
    db _,N,N,N,W,K,N,N,N,N,K,W,N,N,N,_
    db _,N,N,N,W,W,N,N,N,N,W,W,N,N,N,_
    db _,N,N,N,N,N,N,N,N,N,N,N,N,N,N,_
    db _,_,N,N,N,N,S,S,S,S,N,N,N,N,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,K,K,K,S,S,S,S,K,K,K,_,_,_
    db _,_,K,K,K,K,K,_,_,K,K,K,K,K,_,_
    db _,_,K,K,K,K,K,_,_,K,K,K,K,K,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_goomba_flat:
    times 10*16 db _
    db _,_,_,N,N,N,N,N,N,N,N,N,N,_,_,_
    db _,_,N,N,W,K,N,N,N,N,K,W,N,N,_,_
    db _,N,N,N,N,N,N,N,N,N,N,N,N,N,N,_
    db _,_,S,S,S,S,S,S,S,S,S,S,S,S,_,_
    db _,_,K,K,K,_,_,_,_,_,_,K,K,K,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_koopa:
    db _,_,_,_,_,_,Y,Y,Y,Y,_,_,_,_,_,_
    db _,_,_,_,_,Y,Y,K,Y,Y,Y,_,_,_,_,_
    db _,_,_,_,_,Y,Y,W,Y,Y,Y,_,_,_,_,_
    db _,_,_,_,_,_,Y,Y,Y,Y,_,_,_,_,_,_
    db _,_,_,_,_,_,_,Y,Y,_,_,_,_,_,_,_
    db _,_,_,_,G,G,G,G,G,G,G,G,_,_,_,_
    db _,_,_,G,G,D,G,G,G,G,D,G,G,_,_,_
    db _,_,G,G,G,G,D,G,G,D,G,G,G,G,_,_
    db _,_,G,D,G,G,G,G,G,G,G,G,D,G,_,_
    db _,_,G,G,G,G,G,G,G,G,G,G,G,G,_,_
    db _,_,W,W,W,W,W,W,W,W,W,W,W,W,_,_
    db _,_,_,W,W,W,W,W,W,W,W,W,W,_,_,_
    db _,_,_,_,Y,Y,Y,_,_,Y,Y,Y,_,_,_,_
    db _,_,_,Y,Y,Y,_,_,_,_,Y,Y,Y,_,_,_
    db _,_,Y,Y,Y,_,_,_,_,_,_,Y,Y,Y,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_shell:
    times 6*16 db _
    db _,_,_,_,G,G,G,G,G,G,G,G,_,_,_,_
    db _,_,_,G,G,W,G,G,G,G,W,G,G,_,_,_
    db _,_,G,G,G,G,D,G,G,D,G,G,G,G,_,_
    db _,_,G,D,G,G,G,G,G,G,G,G,D,G,_,_
    db _,_,G,G,G,G,G,G,G,G,G,G,G,G,_,_
    db _,_,W,W,W,W,W,W,W,W,W,W,W,W,_,_
    db _,_,W,K,W,W,W,W,W,W,W,W,K,W,_,_
    db _,_,_,W,W,W,W,W,W,W,W,W,W,_,_,_
    db _,_,_,_,W,W,W,W,W,W,W,W,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_mushroom:
    db _,_,_,_,_,R,R,R,R,R,R,_,_,_,_,_
    db _,_,_,R,R,R,W,W,W,W,R,R,R,_,_,_
    db _,_,R,R,R,W,W,W,W,W,W,R,R,R,_,_
    db _,R,R,W,R,W,W,W,W,W,W,R,W,R,R,_
    db _,R,W,W,R,R,W,W,W,W,R,R,W,W,R,_
    db _,R,W,W,R,R,R,R,R,R,R,R,W,W,R,_
    db _,R,R,R,R,R,R,R,R,R,R,R,R,R,R,_
    db _,R,R,R,R,R,R,R,R,R,R,R,R,R,R,_
    db _,_,R,R,R,R,R,R,R,R,R,R,R,R,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,S,S,K,S,S,S,S,K,S,S,_,_,_
    db _,_,_,S,S,K,S,S,S,S,K,S,S,_,_,_
    db _,_,_,S,S,S,S,S,S,S,S,S,S,_,_,_
    db _,_,_,_,S,S,S,S,S,S,S,S,_,_,_,_
    db _,_,_,_,_,S,S,S,S,S,S,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

spr_coin:
    db _,_,_,_,_,_,Y,Y,Y,Y,_,_,_,_,_,_
    db _,_,_,_,_,Y,Y,W,Y,Y,Y,_,_,_,_,_
    db _,_,_,_,Y,Y,W,Y,Y,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,W,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,N,Y,Y,Y,_,_,_,_
    db _,_,_,_,Y,Y,Y,Y,Y,Y,Y,Y,_,_,_,_
    db _,_,_,_,_,Y,Y,Y,Y,Y,Y,_,_,_,_,_
    db _,_,_,_,_,_,Y,Y,Y,Y,_,_,_,_,_,_
    db _,_,_,_,_,_,_,_,_,_,_,_,_,_,_,_

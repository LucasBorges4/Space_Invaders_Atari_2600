; Used DASM to compile
;   see https://github.com/Julio-Rats/dasm
;
; Command to compile:
;   dasm SpaceInvaders.asm -oSpaceInvaders.bin -f3
;

    PROCESSOR 6502
    INCLUDE "vcs.h"

;===================================================================
;                     TV SYSTEM DEFINITION
;===================================================================
SYSTEM_TV = "NTSC"  ; (ONLY NTSC FOR NOW)

;===================================================================
;                         NTSC 60 FPS
    IF SYSTEM_TV == "NTSC"

;   Number of Hot Scanlines
KERNEL_SCANLINE     = 192
;   Timers
VBLANK_TIMER        = 36  ; Was 51: time moved to the kernel (Devil rows)
FRAME_TIMER         = 221 ; Was 249, now counts only from the end of the Devil rows (-5: logic moved to overscan)
OVERSCAN_TIMER      = 88  ; Game logic + score rebuild (262 lines with 84..92 for VBLANK 36 / FRAME 221)
;   Color Hex NTSC
BACK_COLOR          = $00
PF_COLOR            = $06
FLOOR_COLOR         = $E2
PLAYER_COLOR        = $C4
LEFT_SCORE_COLOR    = $C4
RIGHT_SCORE_COLOR   = $F6
LEFT_LIMIT_COLOR    = $F6
RIGHT_LIMIT_COLOR   = $C4
ENEMY_COLOR         = $16
DEFENSE_COLOR       = $34

;===================================================================
;                      OTHERS
    ELSE
        ECHO "TV SYSTEM NOT SUPPORTED!"
        ERR
    ENDIF
;===================================================================

;===================================================================
;                       Global Constants
;===================================================================
;   Scanlines reserved at the top of the play area for the Devil.
;   Every vertical position below is pushed down by this amount.
DEVIL_SHIFT     = 16
;   Scanlines the ground (player, defense, floor) is pushed down, making the floor thinner
; and the play area taller. Aliens still start at the same place (see ENEMY_DIST).
GROUND_DROP     = 8
GROUND_SCAN     = KERNEL_SCANLINE+DEVIL_SHIFT+GROUND_DROP-8

;   Size and Lengths
PLAYER_LEN      = 11
ALIEN_LEN       = 10
DEFENSE_LEN     = 9
ALIENS_LINES    = 6
ALIENS_INTER    = 8
SPEED_TB_LEN    = Dstrc_tb-Speed_tb

;   Start Positions
PLAYER_START    = 75
ALIENS_START    = 22
DEFENSE_START   = 42

;   Scanline Position
PLAYER_SCAN     = [GROUND_SCAN-PLAYER_LEN-1]
ENEMY_DIST      = [PLAYER_SCAN-152-GROUND_DROP]
DEF_SCAN        = [PLAYER_SCAN-27]

;   Speeds
PLAYER_SPEED    = 1
ALIENS_X_SPEED  = 1
ALIENS_Y_SPEED  = ALIEN_LEN
ALS_FRAME_MOVE  = 16            ; Frames per step at the start (was 32)
MSL_SPEED       = 5

;   Limits
PLAYER_L_LIMIT  = 10      ; Was 33 (limit marks are placed in VBlank from these values)
PLAYER_R_LIMIT  = 150     ; Was 123
ALIENS_L_LIMIT  = 22
ALIENS_DR_LIMIT = 49
ALIENS_DY_LIMIT = [PLAYER_SCAN-(ALIEN_LEN+ALIENS_INTER)*ALIENS_LINES+ALIENS_INTER-4]

;   Random Number Utils
TAPS            = $B8
SEED            = 13

;   Probabilistics Used
PROB_DEFENSE_DMG = [255 * 60/100]

;   Devil (boss at the top of the screen, sprite in _sprite.asm)
DEVIL_LEN       = 16            ; Sprite height (scanlines)
DEVIL_START     = 64            ; Start X-pos (left Devil, the twin is 64 px to the right)
DEVIL_L_LIMIT   = 40            ; Min X-pos (kernel writes GRP/COLUP up to pixel ~34)
DEVIL_R_LIMIT   = 88            ; Max X-pos (twin at +64 must stay on screen)
LIVES_START     = 3
START_DELAY     = 30            ; Frames with Fire released before Fire can start a game
DEVIL_TWIN_DX   = 64            ; Distance between the twins (NUSIZ two copies wide)
DEVIL_FIRE_TIME = 120           ; Frames between shots (2 seconds at 60 FPS)
DEVIL_HIT_SCAN  = 26            ; Player missile with MSL_SCAN below this is in the Devil rows
SHOT_START_SCAN = 20            ; Devil shot start (same units as MSL_SCAN)
SHOT_END_SCAN   = [PLAYER_SCAN+4]   ; Shot leaves the screen
SHOT_PLYR_SCAN  = [PLAYER_SCAN-24]  ; From here a P0 collision under the player X means a hit
SHOT_DEF_SCAN   = [DEF_SCAN-14]     ; From here a P0 collision means defense/alien absorbed it

;===================================================================
;===================================================================
;           VARIABLES RAM ($0080-$00FF)(128B RAM)

    SEG.U   VARIABLES
    ORG     $0080

RANDOM_NUMBER   ds  1   ; Random Number :)

FRAME_COUNT     ds  1   ; Frame Count
SCANLINE_COUNT  ds  1   ; Temp for Ajust Number of Scanline Passed

PLAYER_POS      ds  1   ; Player X-pos

SCORE_VALUE     ds  4   ; Left and Rigth Score Value (1 Byte for 2 Digits, 2 Bytes for each side)
SCORE_INDEX     ds  8   ; Index to Indirect PTR, Relative to Number0 + Score_value*5 (one for each digit)

MSL_POS         ds  3   ; Player, Alien1, Alien2 X-pos
MSL_SCAN        ds  3   ; Player, Alien1, Alien2 Y-pos
MSL_STAT        ds  1   ; Missile Status (See Below)
;      MSL_STAT DECODER
;   Bit            Status
;
;    7          Player Missile
;    6         Alien 1º Missile
;    5         Alien 2º Missile
;
;   0-1      Current Missile Draw   bit 0: Player MSL -- bit 1: Aliens MSL

MSL_CURRSCAN    ds  1   ; Missile Current Scanline Delay
MSL_RLTVSCAN    ds  1   ; Relative Distance to Next Missile - Only used in Alien Missile Frame'
MSL_NEXTPOS     ds  1   ; Next Missile Pos                  - Only used in Alien Missile Frame

ALIENS_POS      ds  1   ; Alien X-pos (First Line and Collumn)
ALIENS_SCAN     ds  1   ; Alien Y-pos
ALIENS_SPEED    ds  1   ; Frames Need to Move Aliens
ALIENS_MASK     ds  1   ; Control of direction and Orientation (See Below)
;      ALIENS_MASK DECODER
;   Bit                    Status
;
;    7          Direction  0: Right  1: left
;    6         Orientation 0: Normal 1: Mirrored
;

ALIENS_STAT     ds  6   ; Alien Status (bit 0 to 5, Alive Alien := 1)
COLLUMNS_ALIVE  ds  1   ; Collumns of Living Aliens in the Previous Frame
ALIENS_NUM      ds  1   ; Used to count how many lines are left to draw
ALIENS_COUNT    ds  1   ; Number of Current Lines of Aliens

ALIENS_CURR     ds  2   ; Get Current PTR GRP Alien

ALIENS_DELAY    ds  2   ; PTR for Time ajust for X-pos Aliens

ALIENS_R_LIMIT  ds  1   ; Max Right Position for Aliens Sprite
ALIENS_Y_LIMIT  ds  1   ; Max vertical Position for Aliens Sprite

DEFENSE_POS     ds  1   ; Base Defense X-Pos
DEFENSE_SHAPE   ds  27  ; Base Defense Shape

POINTER_GRP     ds  12  ; Dedicated memory for indirect pointers for building graphs (shapes)
;   --- Variable no longer used ---
; PLAYER_GRP      ds  2   ; Player PTR GRP
; SCORE_GRP       ds  2   ; PTR to $FF04 --> decremented for each line of the score (counter and pointer :p)
; ALIENS_GRP      ds  12  ; Aliens PTR GRP
;   --- End ---
TEMP_SCORE_ATT  ds  1   ; Used to Rotations ATT Aliens and Socre, Generic Temporary

DEVIL_POS       ds  1   ; Devil X-pos
DEVIL_DIR       ds  1   ; Bit 7: 0 Right / 1 Left
DEVIL_MASK      ds  1   ; $FF Devil alive (drawn), $00 Devil dead
LIVES           ds  1   ; Lives left (0: waiting for Fire/Reset to start a game)
DEVIL_TWINS     ds  1   ; Bit 0: left Devil alive, bit 1: right Devil alive, bit 7: next shooter (1 right)
DEVIL_TIMER     ds  1   ; Frames until the next shot
SHOT_XL         ds  1   ; Devil shot X-pos, fixed point 8.8 (fraction)
SHOT_XH         ds  1   ;                                  (integer)
SHOT_VXL        ds  1   ; Devil shot X speed per frame, signed 8.8
SHOT_VXH        ds  1
SHOT_SCAN       ds  1   ; Devil shot Y-pos (same units as MSL_SCAN)
ALIEN_COLOR     ds  1   ; Aliens base hue, +$20 at each alien step (bits 7-5 used)
ROW_COLOR       ds  1   ; Color of the alien row being drawn (kernel)
SCORE_ROW       ds  1   ; Score row rebuilt in this frame's overscan (4..0)
SCORE_PF        ds  20  ; Score playfield, 4 tables x 5 rows: PF1 left, PF2 left, PF1 right, PF2 right
;   $F7-$FF are left for the stack
;   The Devil shot is active while MSL_STAT bit 6 is set, and it is drawn
; with the ball in the "aliens" missile frame (MSL_STAT bit 0 = 1)

;=============================================================================================
;=============================================================================================
;                           CODE SEGMENT

    SEG     CODE
    ORG     $F000     ; Start of "Cart Area" (See Atari Memory Map)

;=============================================================================================
;                           CPU ENTRYPOINT
;=============================================================================================
BootGame:
    SEI
    CLD
;   Clear Memory
    LDX #0
    TXA
    TXS
ClearMemory:
    DEX
    PHA
    BNE ClearMemory
    PHA

;   Get Seed for random numbers generation
    LDA INTIM
    BNE NoNULLSeed      ; Check Null Seed (zero)
    LDA #SEED           ; Default Seed with INTIM returns NULL (zero)
NoNULLSeed:
    STA RANDOM_NUMBER

    JSR NewRound
;   Stopped until Fire/Reset (LIVES = 0)
    LDA #0
    STA ALIENS_SPEED
    LDA #START_DELAY
    STA DEVIL_TIMER

;   Start VBlank period
    LDA #%10000010      ; Starting VBlank
    STA VBLANK

;=============================================================================================
;                              NEW FRAME CYCLE
;=============================================================================================
StartFrame:
;   Sync with TV
    LDA #%00001110      ; Vertical sync is signaled by VSYNC's bit 1...

VsyncWait:
    STA WSYNC           ; (WSYNC write => wait for end of scanline)
    STA VSYNC
    LSR
    BNE VsyncWait

;   Set time for vertical blank period
    LDA #VBLANK_TIMER   ; Timing VBlank Scanlines
    STA TIM64T

;   Decrement Counter Frame
    DEC FRAME_COUNT

;   First alien row color: base hue | $16 (odd hue, never gray, luminance 6)
    LDA ALIEN_COLOR
    ORA #$16
    STA ROW_COLOR

;=============================================================================================
;=============================================================================================
;                                VBLANK CODE AREA
;=============================================================================================
;=============================================================================================
;   Reset Back Color
    LDA #BACK_COLOR
    STA COLUBK
    LDA #PF_COLOR
    STA COLUPF

;   Prepare Color for Score
    LDA #LEFT_SCORE_COLOR
    STA COLUP0
    LDA #RIGHT_SCORE_COLOR
    STA COLUP1

;   Playfield Score Mode
    LDA #$02
    STA CTRLPF

;   Devil is drawn first: one copy, no vertical delay
;   (the kernel switches to the aliens setup right after the Devil)
    LDA #0
    STA VDELP0
    STA VDELP1
    STA NUSIZ0
    STA NUSIZ1

;   Score kernel uses no PF0
    LDA #0
    STA PF0

;   Calculates relative indexes for Scores
    JSR SetIndexScore

;   Speed Aliens
    JSR ChangeAliensSpeed

;   Move Aliens
    JSR LogicAliens
    JSR MoveSpritesAliens

;   Position the Devil(s): P0 and P1 overlaid, NUSIZ for the twins
    JSR PositionDevils
;   Player movement limit marks on the floor (M0 left, M1 right)
    LDA #PLAYER_L_LIMIT
    INX
    JSR SetHorizPos
    LDA #PLAYER_R_LIMIT
    INX
    JSR SetHorizPos

;   Move Devil and its shot
    JSR LogicDevil

;   Move Missel
    JSR LogicMissile

;=============================================================================================
;                              INPUT CONTROL PROCESSING AREA
;=============================================================================================
;   Input Code

;   No lives: waiting for Fire (or the Reset switch, checked at NoMove) to start
    LDA LIVES
    BNE GameRunning
    JSR WaitStart
    JMP NoMove
GameRunning:
;   Check End Game
    LDA ALIENS_SPEED
    BEQ NoMove
;   Check Shot in Progress
    LDA MSL_STAT
    BMI GetMove
;   Buttom Press
    BIT INPT4
    BMI GetMove
    LDA PLAYER_POS
    CLC
    ADC #$04
    STA MSL_POS         ; Ball is positioned every frame in LogicMissile
    LDA #[PLAYER_SCAN-20]
    STA MSL_SCAN
    LDA #%10000000
    ORA MSL_STAT
    STA MSL_STAT
GetMove:
;   Get Directional Controls
    BIT SWCHA
    BPL RightMove
    BVC LeftMove
    JMP NoMove
RightMove:
;   Check Right Move Available
    LDA PLAYER_POS
    CMP #[PLAYER_R_LIMIT-5]
    BCS NoMove
    ADC #PLAYER_SPEED
    STA PLAYER_POS
    JMP NoMove
LeftMove:
;   Check Left Move Available
    LDA PLAYER_POS
    CMP #[PLAYER_L_LIMIT+1]
    BCC NoMove
    SBC #PLAYER_SPEED
    STA PLAYER_POS
NoMove:
;   Hard Reset
    LDA SWCHB
    AND #1
    BNE NoPressReset
StartGame:
;   ResetGame does not fit in the VBlank: request it, the overscan runs it
    LDA #[LIVES_START|$80]
    STA LIVES
NoPressReset:

;=============================================================================================
;                              WAIT FOR VBLANK FINISH
;=============================================================================================
;   Wait Rest of Existing VBlank (Async Clock)
WaitVblankEnd:
;   BMI: past zero the timer counts every cycle and this loop could miss the zero
; again and again (up to ~23 extra scanlines). Legit values here are < 128.
    LDA INTIM
    BMI VblankTimeUp
    BNE WaitVblankEnd
VblankTimeUp:
    LDA #0

;   Register Y for Count Hot Scanlines
    TAY ; A:=0 -> Y
    STA SCANLINE_COUNT
    STA WSYNC

;   Apply Moves in Buffers
    STA HMOVE

;   Clear Collisions (New Frame)
    STA CXCLR

;   Kernel timer starts after the Devil rows (fixed number of scanlines),
;   see "Line 4" below. FRAME_TIMER alone (max 255) is not long enough for the whole kernel

;   VBlank and Disable Latches Inputs
    LDA #%10000000
;   Out VBlank (Magic Starts Here !!)
    STA VBLANK  ; Stop VBlank

;=============================================================================================
;=============================================================================================
;=============================================================================================
;                                        KERNEL
;=============================================================================================
;=============================================================================================
;=============================================================================================
;
;                         PRINT SCREEN MOMENT (HOT SCANLINES)
;
;   Start Visible Scanlines
;   Kernel Code

;   --- Draw Score Points ---
;   10 scanlines, 5 rows of 2 lines. Each side shows 4 digits: 2 in PF1 and 2 in PF2
; (PF0 stays empty). The 4 bytes of each row are prebuilt in SCORE_PF (overscan),
; so every line shows all the digits (asymmetric playfield, score mode colors).
;   Write windows: PF1 left < 28, PF2 left < 38, PF1 right 39-54, PF2 right 50-65
;   First line (row 4) right here, VBlank was turned off at cycle 11
    LDA SCORE_PF+4          ; 3  (14)
    STA PF1                 ; 3  (17)
    LDA SCORE_PF+9          ; 3  (20)
    STA PF2                 ; 3  (23)
    LDA SCORE_PF+14         ; 3  (26)
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2  (38)
    STA PF1                 ; 3  (41)
    LDA SCORE_PF+19         ; 3  (44)
    NOP                     ; 2
    NOP                     ; 2  (48)
    STA PF2                 ; 3  (51)
;   The other 9 lines, row = Y/2
    LDY #8
LoopDrawScore:
    TYA
    LSR
    TAX
    STA WSYNC
    LDA SCORE_PF,X          ; 4  (4)
    STA PF1                 ; 3  (7)
    LDA SCORE_PF+5,X        ; 4  (11)
    STA PF2                 ; 3  (14)
    LDA SCORE_PF+10,X       ; 4  (18)
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2
    NOP                     ; 2  (38)
    STA PF1                 ; 3  (41)
    LDA SCORE_PF+15,X       ; 4  (45)
    NOP                     ; 2
    NOP                     ; 2  (49)
    STA PF2                 ; 3  (52)
    DEY                     ; 2  (54)
    BPL LoopDrawScore       ; 3  (57)
;   Let the last line finish before clearing the playfield
    STA WSYNC
    LDA #0
    STA PF2
;-------------------------------

;   Disable PF and Remove Score Mode
    LDA #0
    STA PF1
    STA CTRLPF
;   Clear Buffers of Moves, made in VBlank
    STA HMCLR
;   Set Color to Aliens
    LDA #ENEMY_COLOR
    STA COLUP0
    STA COLUP1
    DEC MSL_CURRSCAN
    DEC MSL_CURRSCAN

;   Adjusts pointers used by score
;   Set Based Aliens GRP
    BIT ALIENS_MASK
    BVS InverseSprite
    LDA #>SpriteEnemieLine1
    LDY #<SpriteEnemieLine1
    JMP LoadTempSprite
;   Never executed: keeps the timed kernel below at the addresses it was validated with
; (page crossings of WaitEnemies/PlayerAlive/LoopDrawDefense branches). Retune if the
; code above this point changes size.
    DS.B 4, $EA
InverseSprite:
    LDA #>SpriteEnemieLine1_I
    LDY #<SpriteEnemieLine1_I
LoadTempSprite:
    STA ALIENS_CURR+1
    STY ALIENS_CURR

;   Set First Line of Aliens
    LDA ALIENS_STAT+5
    STA TEMP_SCORE_ATT
    LDX #11
LoopSetAliensL1Grp:
    ROR TEMP_SCORE_ATT
    BCS AlienL1Alive
    LDA #>SpritEmpty
    LDY #<SpritEmpty
    JMP SetAlienL1
AlienL1Alive:
    LDA ALIENS_CURR+1
    LDY ALIENS_CURR
SetAlienL1:
    STA POINTER_GRP,X
    DEX
    STY POINTER_GRP,X
    DEX
    BPL LoopSetAliensL1Grp

;   Scanlines used in Score
    LDY #14

;   P1 X-pos of Aliens, precomputed for the repositioning after the Devil
    LDA ALIENS_POS
    CLC
    ADC #16
    STA TEMP_SCORE_ATT

;------------------- Main loop for drawing Devil -------------------
;   P0 and P1 overlaid at DEVIL_POS, each with its own color per row (doubleColor)
;   Cycle count (worst case) in comments, the loop must stay below 76
    LDX #0
DrawDevil:
    STA WSYNC
    LDA Default11,X         ; 4  (4)   tables are aligned, no page cross
    AND DEVIL_MASK          ; 3  (7)
    STA GRP0                ; 3  (10)
    LDA DefaultColor11,X    ; 4  (14)
    STA COLUP0              ; 3  (17)
    LDA Default12,X         ; 4  (21)
    AND DEVIL_MASK          ; 3  (24)
    STA GRP1                ; 3  (27)
    LDA DefaultColor12,X    ; 4  (31)
    STA COLUP1              ; 3  (34)  --> Devil must start after pixel ~34
    INY                     ; 2  (36)
;   Missile (ball) in the Devil rows
    DEC MSL_CURRSCAN        ; 5  (41)
    LDA MSL_CURRSCAN        ; 3  (44)
    CMP #8                  ; 2  (46)
    LDA #2                  ; 2  (48)
    BCC DevilDrawMSL        ; 2/3
    LSR                     ; 2  (52)
DevilDrawMSL:
    STA ENABL               ; 3  (55)
    INX                     ; 2  (57)
    CPX #DEVIL_LEN          ; 2  (59)
    BNE DrawDevil           ; 2  (61)

;   Clear Devil (GRP0 again in the next lines, before VDEL is turned on)
    LDA #0                  ; 2  (63)
    STA GRP0                ; 3  (66)
    STA GRP1                ; 3  (69)
    LDA ALIENS_POS          ; 3  (72)

;   --- Reposition P0 and P1 for the Aliens (fixed: 3 scanlines) ---
;   Same timing as SetHorizPos, inlined so that it never spills into the next line
;   Line 1: P0 at ALIENS_POS (max 128 -> RESP0 at cycle 63)
    STA WSYNC
    CMP $80
    SEC
DevilPosP0:
    SBC #15
;   This Branch cannot be Borrowed Page (same as SetHorizPos)
    BCS DevilPosP0
    EOR #7
    ASL
    ASL
    ASL
    ASL
    STA.W RESP0             ; Absolute mode, same cycles as RESP0,X
    STA HMP0
    LDA TEMP_SCORE_ATT
;   Line 2: P1 at ALIENS_POS+16 (max 144 -> RESP1 at cycle 68)
    STA WSYNC
    CMP $80
    SEC
DevilPosP1:
    SBC #15
;   This Branch cannot be Borrowed Page (same as SetHorizPos)
    BCS DevilPosP1
    EOR #7
    ASL
    ASL
    ASL
    ASL
    STA.W RESP1
    STA HMP1
;   Line 3: Apply moves and restore the Aliens setup
    STA WSYNC
    STA HMOVE               ; 3
    LDA #0                  ; 2
    STA GRP0                ; 3  Clear GRP1 old copy (VDEL)
;   Tree Copies - Medium Dist (Aliens Used)
    LDA #$06                ; 2
    STA NUSIZ0              ; 3
    STA NUSIZ1              ; 3
;   Vertical Delay for Aliens
    LDA #1                  ; 2
    STA VDELP0              ; 3
    STA VDELP1              ; 3
    LDA ROW_COLOR           ; 3
    STA COLUP0              ; 3
    STA COLUP1              ; 3  (33)
;   Account the 3 scanlines used above (Y and missile)
    INY                     ; 2
    INY                     ; 2
    INY                     ; 2
    LDA MSL_CURRSCAN        ; 3
    SEC                     ; 2
    SBC #3                  ; 2
    STA MSL_CURRSCAN        ; 3
    CMP #8                  ; 2
    LDA #2                  ; 2
    BCC DevilDrawMSL2       ; 2/3
    LSR                     ; 2
DevilDrawMSL2:
    STA ENABL               ; 3  (61)
;   Line 4: Clear move buffers (counted by WaitEnemies)
    STA WSYNC
    STA HMCLR
;   Start Timer Counter (rest of the kernel, from here to the overscan)
    LDA #FRAME_TIMER
    STA TIM64T

;   --- Wait for Draw Aliens ---
WaitEnemies:
    INY
    JSR TryDrawMSL
    STA WSYNC
    CPY ALIENS_SCAN
    BCC WaitEnemies

;------------------- Main loop for drawing Aliens -------------------

    LDX #11
LoopRelativeDelayAliens:
    DEX
    BNE LoopRelativeDelayAliens

    STY SCANLINE_COUNT
    LDY #[ALIEN_LEN-1]
    JMP (ALIENS_DELAY)      ; Indirect Jump
JmpDelay:       ; Aliens Position  /  Relative Byte Code Jump
    CMP $80     ; 121-129   -22
    CMP $80     ; 112-120   -20
    CMP $80     ; 103-111   -18
    CMP $80     ; 94-102    -16
    CMP $80     ; 85-93     -14
    CMP $80     ; 76-84     -12
    CMP $80     ; 67-75     -10
    CMP $80     ; 58-66     -8
    CMP $80     ; 49-57     -6
    CMP $80     ; 40-48     -4
    CMP $80     ; 31-39     -2
DrawEnemies:    ; 22-30      0
    CMP $80

;   Odd Scanline
    LDA (POINTER_GRP+10),Y      ; Alien 6
    TAX
    LDA (POINTER_GRP),Y         ; Alien 1
    STA GRP0                    ;   GRP0A == Alien 1
    LDA (POINTER_GRP+2),Y       ; Alien 2
    STA GRP1                    ;   GRP0A/GRP0B == Alien 1  ;  GRP1A == Alien 2
    LDA (POINTER_GRP+4),Y       ; Alien 3
    STA GRP0                    ;   GRP0A == Alien 3/GRP0B == Alien 1  ;  GRP1A/GPR1B == Alien 2
    LDA (POINTER_GRP+6),Y       ; Alien 4
    STA GRP1                    ;   GRP0A/GRP0B == Alien 3  ;  GRP1A == Alien 4/GPR1B == Alien 2
    LDA (POINTER_GRP+8),Y       ; Alien 5
    STA GRP0                    ;   GRP0A == Alien 5/GRP0B == Alien 3  ;  GRP1A/GPR1B == Alien 4
    STX GRP1                    ;   GRP0A/GRP0B == Alien 5  ;  GRP1A == Alien 6/GPR1B == Alien 4
    STX GRP0                    ;   GRP0A == Alien 6/GRP0B == Alien 5  ;  GRP1A/GPR1B == Alien 6

;   Delay 11 Cycles with no cross page, else 10 cycles
    PHA
    PLA
    NOP
    NOP
    DEC MSL_CURRSCAN
    DEC MSL_CURRSCAN

;   Even Scanline
    DEY
    LDA (POINTER_GRP+10),Y      ; Alien 6
    TAX
    LDA (POINTER_GRP),Y         ; Alien 1
    STA GRP0                    ;   GRP0A == Alien 1
    LDA (POINTER_GRP+2),Y       ; Alien 2
    STA GRP1                    ;   GRP0A/GRP0B == Alien 1  ;  GRP1A == Alien 2
    LDA (POINTER_GRP+4),Y       ; Alien 3
    STA GRP0                    ;   GRP0A == Alien 3/GRP0B == Alien 1  ;  GRP1A/GPR1B == Alien 2
    LDA (POINTER_GRP+6),Y       ; Alien 4
    STA GRP1                    ;   GRP0A/GRP0B == Alien 3  ;  GRP1A == Alien 4/GPR1B == Alien 2
    LDA (POINTER_GRP+8),Y       ; Alien 5
    STA GRP0                    ;   GRP0A == Alien 5/GRP0B == Alien 3  ;  GRP1A/GPR1B == Alien 4
    STX GRP1                    ;   GRP0A/GRP0B == Alien 5  ;  GRP1A == Alien 6/GPR1B == Alien 4
    STX GRP0                    ;   GRP0A == Alien 6/GRP0B == Alien 5  ;  GRP1A/GPR1B == Alien 6

;   Check the Missile draw
    LDA MSL_CURRSCAN
    CMP #8
    BCC TryDrawMSL1
    LDA #0
    BCS TryDrawMSL2
TryDrawMSL1:
    NOP
    LDA #2
TryDrawMSL2:
    STA ENABL

    DEY
    BPL DrawEnemies

;   Stop Drawn Aliens
    LDA #0
    STA GRP0
    STA GRP1
    STA GRP0

;   Check End of Aliens Lines
    DEC ALIENS_NUM
    BEQ ExitAliens
    DEC ALIENS_COUNT
    LDX ALIENS_COUNT
    LDA ALIENS_STAT-1,X
    STA TEMP_SCORE_ATT
;   Set Next Line Sprites (Pointer Arithmetic)
    LDA ALIENS_CURR
    CLC
    ADC #ALIEN_LEN
    STA ALIENS_CURR

    DEC MSL_CURRSCAN

;   Set Aliens Sprite
    LDX #11
LoopSetAliensGrp:
    ROR TEMP_SCORE_ATT
    BCS AlienAlive      ; 2/3
    LDA #>SpritEmpty    ; 2 (2)
    LDY #<SpritEmpty    ; 2 (4)
    JMP SetAlien        ; 3 (6)
AlienAlive: ; 3
    LDA ALIENS_CURR+1   ; 3 (3)
    LDY ALIENS_CURR     ; 3 (6)
SetAlien:   ; 9
    STA POINTER_GRP,X
    DEX
    STY POINTER_GRP,X
    DEX
    BPL LoopSetAliensGrp
;   Restore Y-Count Scanline
    LDA #[ALIEN_LEN+4]
    CLC
    ADC SCANLINE_COUNT
    TAY

    DEC MSL_CURRSCAN
    DEC MSL_CURRSCAN

    LDX #[ALIENS_INTER-4]
;   Adjustment in Scanline Count (too much delay consumes a Scanline naturally)
    LDA ALIENS_POS
    CMP #$55
    BCC LoopInterAliens
    DEX                         ; Spend one scanline less
    INY                         ; Increments the Scanline counter
LoopInterAliens:                ; Consume Unused Scanlines Between Aliens Lines
    JSR TryDrawMSL
    INY
    DEX
    STA WSYNC
    BNE LoopInterAliens

    DEC MSL_CURRSCAN

;   Next alien row gets the next hue (aliens are blank here, GRP = 0)
;   Exactly 20 cycles, compensated by 4 fewer iterations (5 cycles each) below
    LDA ROW_COLOR       ; 3
    CLC                 ; 2
    ADC #$20            ; 2
    STA ROW_COLOR       ; 3
    STA COLUP0          ; 3
    STA COLUP1          ; 3
    NOP                 ; 2
    NOP                 ; 2  (20)

;   Prepare for Another Loop
    LDX #6              ; Delay in LoopRelativeDelayAliens (was 10)
    JMP LoopRelativeDelayAliens

;----------------------------- Exit Aliens -----------------------------

ExitAliens:
    LDA SCANLINE_COUNT
    CLC
    ADC #ALIEN_LEN
    STA SCANLINE_COUNT
    TAY


;   Jump if Aliens Land (No Print Player)
    CPY #[PLAYER_SCAN-4]
    BCC PlayerAlive

;   Player Is Dead
    LDA #$10
    STA NUSIZ0
    STA NUSIZ1
    STA WSYNC
;   Delay to print the shot limits in the right and left position
    LDX #2
PlayerDeadAjustScan:
    DEX
    BNE PlayerDeadAjustScan
    NOP
    JMP PlayerDeadJmp


;   Play Alive
PlayerAlive:
    LDA #0
    STA VDELP0
    STA VDELP1
;   Jump if Aliens "Destroy" Base Defense
    CPY #[DEF_SCAN-3]
;   Defense Is Destroyed
    BMI DefenseNotIsGone
    ; JSR TryDrawMSL
;   8 cycles Delay / 24 Color Clocks
    LDA ($80,X)     ; Delay
    NOP             ; Delay
    INY
NoScanConsume:
    JMP DefenseIsGone

DefenseNotIsGone:
;   8 cycles Delay / 24 Color Clocks
    LDA ($80,X)     ; Delay
    NOP             ; Delay

;   Prepare GRP0 for 3 Copies Medium for Base Defense Drawn
    LDA #6
    STA NUSIZ0
;   Set Color of Base Defense
    LDA #DEFENSE_COLOR
    STA COLUP0
;   Set Position of Base Defense
    LDA DEFENSE_POS
    LDX #0
    INY
    JSR SetHorizPos
    INY
    STA WSYNC
    STA HMOVE

;   Wait for time to draw the 3 defensive barriers
WaitDefense:
    INY
    JSR TryDrawMSL
    STA WSYNC
    STA HMCLR
    CPY #[DEF_SCAN-1]
    BCS WaitDefense2
    INY
    JSR TryDrawOrChangeMSL
    STA WSYNC
    STA HMOVE
    CPY #[DEF_SCAN-1]
    BCC WaitDefense
WaitDefense2:

;   Saving the current Scanline count
    INY
    STY SCANLINE_COUNT

;   Delay for GRP exchange at correct time
    LDY #13
LoopRelativeDelayDefense:
    DEY
    BNE LoopRelativeDelayDefense

;------------------- Main loop for drawing Defense -------------------
;   Time-synchronized loop to draw defenses
    LDX #0
LoopDrawDefense:
    DEC MSL_CURRSCAN
    LDA MSL_CURRSCAN
    CMP #8
    BCC TryDrawMSL3
    LDA #0
    BCS TryDrawMSL4
TryDrawMSL3:
    NOP
    LDA #2
TryDrawMSL4:
    STA ENABL

;   Draw Defenses
    LDA DEFENSE_SHAPE,X
    STA GRP0
;   Delay 4 Cycles
    NOP
    NOP
    LDA [DEFENSE_SHAPE+DEFENSE_LEN],X
    STA GRP0
;   Delay 4 Cycles
    NOP
    NOP
    LDA [DEFENSE_SHAPE+2*DEFENSE_LEN],X
    STA GRP0

    LDY #5
LoopDelayDefense:
    DEY
    BNE LoopDelayDefense

    DEC MSL_CURRSCAN
    LDA MSL_CURRSCAN
    CMP #8
    BCC TryDrawMSL5
    LDA #0
    BCS TryDrawMSL6
TryDrawMSL5:
    NOP
    LDA #2
TryDrawMSL6:
    STA ENABL

    LDA DEFENSE_SHAPE,X
    STA GRP0
;   Delay 4 Cycles
    NOP
    NOP
    LDA DEFENSE_SHAPE+DEFENSE_LEN,X
    STA GRP0
;   Delay 4 Cycles
    NOP
    NOP
    LDA [DEFENSE_SHAPE+2*DEFENSE_LEN],X
    STA GRP0
;   Delay 10 Cycles
    ROL $80
    ROR $80
    INC SCANLINE_COUNT
;   Absolute mode: +1 cycle. The original loop got this cycle from BNE crossing a page,
;   now the loop sits in one page, so the cycle is spent here (same place: end of loop)
    INC.W SCANLINE_COUNT
    INX
    CPX #9
    BNE LoopDrawDefense

;------------------- Exit Defense -------------------

    LDA #0
    STA GRP0
    LDY SCANLINE_COUNT
    INY

;   After Defense or Aliens (def destroyed)
DefenseIsGone:
;   Player GRP set
    LDA #<SpritePlayer
    STA POINTER_GRP
    LDA #>SpritePlayer
    STA POINTER_GRP+1
;   Set Player Pos
    LDA PLAYER_POS
    LDX #0
    JSR SetHorizPos

WaitPlayer:
    JSR TryDrawOrChangeMSL
    INY
    STA WSYNC
    STA HMOVE
    CPY #[PLAYER_SCAN-3]
    BCS WaitPlayer2
    JSR TryDrawMSL
    INY
    STA WSYNC
    STA HMCLR
    CPY #[PLAYER_SCAN-3]
    BCC WaitPlayer
WaitPlayer2:
    INY
    STA WSYNC
    LDA #0
    STA ENABL
    STA HMOVE
    INY
    STA WSYNC
    STA HMCLR
;   Start Draw Player
;   Missele/Player Sets
    LDA #$10
    STA NUSIZ0
    STA NUSIZ1
;   Set Player Color
    LDA #PLAYER_COLOR
    STA COLUP0
;   Save in Y Value in X, Y need for Indirect Address
    TYA
    TAX

;------------------- Main loop for drawing Player -------------------
    LDY #[PLAYER_LEN-1]
DrawPlayer:
    INX
;   Ball in the player rows (Devil shot reaching the player)
;   Done before WSYNC to keep the exit timing of this loop (RESM0 below)
    DEC MSL_CURRSCAN
    LDA MSL_CURRSCAN
    CMP #8
    LDA #2
    BCC PlayerDrawMSL
    LSR
PlayerDrawMSL:
    STA ENABL
    STA WSYNC                   ; --> Sync Wsync
    LDA (POINTER_GRP),Y
    STA GRP0
    DEY
    BPL DrawPlayer

;------------------- Exit Player -------------------

    TXA
    TAY
PlayerDeadJmp:
;   Missele 0 Color
    LDA #RIGHT_LIMIT_COLOR
    STA COLUP0
;   Missele 1 Color
    LDA #LEFT_LIMIT_COLOR
    STA COLUP1
;   Limit marks (M0/M1) are positioned in VBlank
    INY
    STA WSYNC
;   Ground Color
    LDA #FLOOR_COLOR
    STA COLUBK
;   Lives icons color (playfield, ball is off in the floor)
    LDA #PLAYER_COLOR
    STA COLUPF
;   End Player
    LDA #0
    STA GRP0
    STA GRP1
    INY
    STA WSYNC
;   Enable Missiles
    LDA #2
    STA ENAM0
    STA ENAM1
;   Lives icons pattern (PF1, left half of the floor)
    LDA LIVES
    AND #3                  ; Bit 7 may be set for one frame (new game request)
    TAX
    LDA LivesPF,X
    STA TEMP_SCORE_ATT
;   Limits Height
    LDX #5
LimLen:
    INY
    STA WSYNC
    LDA TEMP_SCORE_ATT      ; 3
    STA PF1                 ; 3  (6)   Left PF1 (pixels 16-47)
    LDA #0                  ; 2  (8)
    PHA                     ; 3
    PLA                     ; 4
    PHA                     ; 3
    PLA                     ; 4
    PHA                     ; 3
    PLA                     ; 4
    PHA                     ; 3
    PLA                     ; 4  (36)
    NOP                     ; 2  (38)
    STA PF1                 ; 3  (41)  Cleared before the right half PF1 (cycle 54)
    DEX
    BNE LimLen
;   End Limits
    LDA #0
    STA ENABL
    STA ENAM0
    STA ENAM1
    STA HMCLR
;
;   The floor is drawn until the kernel timer ends. Game logic that used to run
; here (behind the floor) now runs in the overscan, so the floor can be thinner.
;   Wait hot Scanlines Over
ScanlineEnd:
    LDA INTIM
    BMI KernelTimeUp        ; See WaitVblankEnd
    BNE ScanlineEnd
KernelTimeUp:

;=============================================================================================
;=============================================================================================
;=============================================================================================
;                                   END OF KERNEL
;=============================================================================================
;=============================================================================================
;=============================================================================================
Overscan:
    STA WSYNC

    LDA #%11000010          ; "Turn Off Cathodic Ray"
;   Starts VBlank and Latches Inputs
    STA VBLANK

    LDA #OVERSCAN_TIMER     ; Timing OverScanlines
    STA TIM8T

;=============================================================================================
;                                 OVERSCAN CODE AREA
;=============================================================================================
;   New game requested in the VBlank (LIVES bit 7): reset here, skip the rest this frame
    BIT LIVES
    BPL NoStartRequest
    JSR ResetGame
    LDA LIVES
    AND #$7F
    STA LIVES
    JMP WaitOverscanEnd
NoStartRequest:

;   Set Direction and Position of Aliens Sprites
    JSR LogicAliens

;   Overscan Code
    JSR RandNumber  ; Temp, only tests

;=============================================================================================
;                              COLLISION PROCESSING AREA
;=============================================================================================

;   Collision Code
;   P0 and Ball Collided. There are 3 cases, Defense, Alien, Player
    BIT CXP0FB
    BVS Collision
;   P1 and Ball Collided, only aliens use P1
    BIT CXP1FB
    BVS Collision
;   Rebuild one row of the score playfield (SCORE_PF), only in frames without
; collision work (both together do not fit in the overscan)
    JSR BuildScoreRow
    JMP NoCollision
Collision:
    JSR BallCollision
NoCollision:

;=============================================================================================
;                                 END OVERSCAN
;=============================================================================================
;   Wait Rest of Existing OverScan (Async Clock)
WaitOverscanEnd:            ; Timing OverScanlines
    LDA INTIM
    BMI OverscanTimeUp      ; See WaitVblankEnd
    BNE WaitOverscanEnd
OverscanTimeUp:
    JMP StartFrame          ; Back to Start

;=============================================================================================
;=============================================================================================
;=============================================================================================
;                               FUNCTION DECLARATION
;=============================================================================================
;=============================================================================================
;=============================================================================================
;   Functions Codes

; FUNCTION RandNumber (None):
;   Get next random number
;   Based in Linear-feedback Shift Register
;
RandNumber:             SUBROUTINE
    LDA RANDOM_NUMBER
    LSR
    BCC NoEOR
    EOR #TAPS
NoEOR:
    STA RANDOM_NUMBER
    RTS


;FUNCTION SetHorizPos (A,X)
;   Where X Represents Values ​for Object (0: Player 0, 1: Player 1, 2: Missile 0, 3: Missile 1, 4: Ball)
;   Where A Contains the Color Clock Value of the Object on the Screen (Collumn Position of Object)
;
;   Function with Extreme Precision of Time Consumption and Triggering of Object Position Recorders,
; with the Same Value as Register A.
;
SetHorizPos:            SUBROUTINE
                    ; CPU Execution Cost and Accumulated Color Clocks (Minimum and Maximum cases After the Loop)
    STA WSYNC       ;  -
    CMP $80         ; 3 (9)
    SEC             ; 2 (15)
LoopDivision: ; Each loop consumes 5 cycles, the last loop consumes 4. The minimum consumption is 4 cycles and the maximum is 59 cycles
    SBC #15         ; 2
;   This Branch cannot be Borrowed Page, as it is in sync with machine cycles to work with precise timing.
    BCS LoopDivision; 2/3
    EOR #7          ; 2 (27/177)
    ASL             ; 2 (33/183)
    ASL             ; 2 (39/189)
    ASL             ; 2 (45/195)
    ASL             ; 2 (51/201)
;   Fast Pos calc P = (A//15)*15+6
    STA RESP0,X     ; 4 (57/207) --> (69/219) --> +5 --> (74/224) --> -68 --> (6/156)
;   Fast Motion calc M = P - A
    STA HMP0,X
    RTS


;FUNCTION BallCollision (None):
;   Collision between Players and Ball,
;    possibilities: aliens, Defense, player hit
;
BallCollision:          SUBROUTINE
;   Which missile was drawn in this frame? (bit 0: 0 Player, 1 Aliens/Devil)
    LDA MSL_STAT
    LSR
    BCC PlayerFrameCollision
    JMP DevilShotCollision  ; WARNING !! Use Trick Change JSR to JMP
PlayerFrameCollision:
    BIT MSL_STAT
    BPL AlienShoot
;   Disable Player MSL
    LDA #$80
    EOR MSL_STAT
    STA MSL_STAT
;   Devil Hit? (missile is in the Devil rows and Devil is alive)
    LDA DEVIL_MASK
    BEQ NoDevilHit
    LDA MSL_SCAN
    CMP #DEVIL_HIT_SCAN
    BCS NoDevilHit
    JMP DevilKilled         ; WARNING !! Use Trick Change JSR to JMP
NoDevilHit:
;   Alien or Defense Hit
;   Rotate Alien collided to delete
    LDA #%11011111
    STA TEMP_SCORE_ATT
;   Detect which collumn collided
    LDA ALIENS_POS
    CLC
    ADC #16
    LDX #5
CheckCollumnCollision:
    CMP MSL_POS
    BCS CollumnDetected
    ADC #16
;   Next Alien to check
    SEC
    ROR TEMP_SCORE_ATT
;   Last one collided
    DEX
    BNE CheckCollumnCollision

CollumnDetected:
;   Check which line collided
    LDA #[[ALIEN_LEN+ALIENS_INTER]*[ALIENS_LINES-1]-ALIENS_LINES-8]
    SEC
    ADC ALIENS_SCAN
    LDX #0
CheckLineCollision:
    CMP MSL_SCAN
    BCC LineDetected
    SBC #[ALIEN_LEN+ALIENS_INTER]
    INX
    JMP CheckLineCollision

;   X := Line Collided
LineDetected:
;   Check Ball Scanline, Make sure there is Defense Collision
    LDA MSL_SCAN
    CMP #[DEF_SCAN-9]      ; Was $88 before the Devil/ground shifts
    BCC AlienCollision
;   Check if Aliens have already destroyed the Defense
    LDA ALIENS_SCAN
    LDY ALIENS_NUM
LoopAliensSumScan:
    CLC
    ADC #ALIEN_LEN+ALIENS_INTER
    DEY
    BNE LoopAliensSumScan
    SEC
    SBC #ALIENS_INTER
    CMP #[DEF_SCAN-2]      ; Was $8F before the Devil/ground shifts
    BCS AlienCollision
    JMP DefenseBallCollision ; WARNING !! Use Trick Change JSR to JMP
;   Any code entered here or below will not be executed!
    ; RTS   ; RTS Implicit above

AlienCollision:
;   Remove hit Alien
    LDA TEMP_SCORE_ATT
    AND ALIENS_STAT,X
    STA ALIENS_STAT,X
;   Increase Score
    SED
    LDA SCORE_VALUE
LoopSumPoints:
    CLC
    ADC #5
    BCC NoCarryScore
;   Increases the 2 most significant Score counters
    STA SCORE_VALUE
    LDA SCORE_VALUE+2
;   DO NOT use INC, it does not operate in decimal mode going from 99 to 9A instead of 00
    ADC #0              ; Carry always 1
    STA SCORE_VALUE+2
    LDA SCORE_VALUE
NoCarryScore:
    DEX
    BPL LoopSumPoints
;   Save the New Score
    STA SCORE_VALUE
    CLD
OutCollision:
    RTS

AlienShoot:
    ; Aliens hit Defense or Player
    RTS


;FUNCTION DefenseBallCollision (None):
;   Aliens or Player hit defense Structure
DefenseBallCollision:   SUBROUTINE
;   Detecting which column was hit
    LDX #0
    LDA MSL_POS
    SEC
    SBC #1
    SBC DEFENSE_POS
LoopSub:
    CMP #8
    BCC PosCollisionFound
    SBC #32     ; 8+24
    INX
    JMP LoopSub

PosCollisionFound:
;Generating bit of position to destroy (table, was a loop of up to 17 ROR)
    TAY
    LDA DefenseBitTab,Y
    STA TEMP_SCORE_ATT

;   Using POINTER_GRP to point to the shape in RAM,
;    while also finding out which of the 3 defenses was hit
    LDY #0
    STY POINTER_GRP+1
    LDA #[DEFENSE_SHAPE-1]
    CLC
LoopDefenseShapeAjust:
    ADC #DEFENSE_LEN
    DEX
    BPL LoopDefenseShapeAjust
    STA POINTER_GRP

;   walk on the shape until you find the collided byte
;   Limited to the DEFENSE_LEN rows of this barrier: with nothing left in the column the
; old walk went on through all the RAM (up to ~25 scanlines, rolling the screen)
NoMissMissile:
    LDA TEMP_SCORE_ATT
    AND (POINTER_GRP),Y
    BNE HitDefense
    DEY
    CPY #[-DEFENSE_LEN]
    BNE NoMissMissile
    RTS

;   Apply to both above, check end of shape
HitDefense:
;   First Hit
    LDA TEMP_SCORE_ATT
    EOR #$FF
    STA TEMP_SCORE_ATT
    AND (POINTER_GRP),Y
    STA (POINTER_GRP),Y
    DEY
    CPY #[-DEFENSE_LEN]
    BEQ OutDefenseCollision
;   Second Hit
;   Check the probability of lateral damage occurring
    LDA RANDOM_NUMBER
    CMP #PROB_DEFENSE_DMG
;   Lateral occurred
    BCS NoLateralDamage
    LSR
    LDA TEMP_SCORE_ATT
    BCC LeftSideDmg
;   Right
    ROR
    JMP ApplyLateralDamage
LeftSideDmg:
;   Left
    SEC
    ROL
;   Make shape lateral damage
ApplyLateralDamage:
    AND TEMP_SCORE_ATT
    STA TEMP_SCORE_ATT
;   Apply Second Hit
NoLateralDamage:
    LDA TEMP_SCORE_ATT
    AND (POINTER_GRP),Y
    STA (POINTER_GRP),Y

OutDefenseCollision:
    RTS


;FUNCTION ResetGame (None):
;   Restart the Game or Prepare for a New Round
ResetGame:              SUBROUTINE
    LDA SCORE_VALUE+2
    CMP SCORE_VALUE+3
    BEQ ScoreEqual
    BCC NoHighScore
    BNE NewHighScore    ;   Better than JMP, always Branch, max +127 Bytes
;   high Score Equal
ScoreEqual:
    LDA SCORE_VALUE+1
    CMP SCORE_VALUE
    BCS NoHighScore
NewHighScore:
    LDA SCORE_VALUE
    STA SCORE_VALUE+1
    LDA SCORE_VALUE+2
    STA SCORE_VALUE+3
NoHighScore:
;   Reset Score
    LDA #0
    STA MSL_STAT
    STA SCORE_VALUE
    STA SCORE_VALUE+2

NewRound:
;   Devil revives each round, no shot on screen
    LDA #$FF
    STA DEVIL_MASK
    LDA #3
    STA DEVIL_TWINS
    LDA #DEVIL_START
    STA DEVIL_POS
    LDA #DEVIL_FIRE_TIME
    STA DEVIL_TIMER
    LDA MSL_STAT
    AND #%10111111
    STA MSL_STAT

;   Board Limits of Aliens
    LDA #ALIENS_DR_LIMIT
    STA ALIENS_R_LIMIT

;   ---- Set Limits and Aliens CFG ----
;   Speed Move Aliens set
    LDA #ALS_FRAME_MOVE
    STA ALIENS_SPEED
    STA FRAME_COUNT

;   Move Direction (Left, Right)
    LDA #$0
    STA ALIENS_MASK

;   Set Aliens Alive
    LDA #%00111111
    STA COLLUMNS_ALIVE
    LDX #ALIENS_LINES
LoopSetAttEnemies:
    STA ALIENS_STAT-1,X
    DEX
    BNE LoopSetAttEnemies

;   ---- Set Positions ----
;   Set Player X-pos
    LDA #PLAYER_START
    STA PLAYER_POS

;   Set Aliens X-Pos
    LDA #ALIENS_START
    STA ALIENS_POS
    LDX #0
    JSR AjustDelayAliens
    LDA ALIENS_POS
    CLC
    ADC #16
    INX
    JSR AjustDelayAliens

;   Set Base Defense X-Pos
    LDA #DEFENSE_START
    STA DEFENSE_POS

;   Set Aliens Y-Pos
    LDA #ENEMY_DIST
    STA ALIENS_SCAN

;   --- Set Base Shape ---
    LDX #[DEFENSE_LEN-1]
LoopLoadDefense:
    LDA SpriteDefense,X
    STA DEFENSE_SHAPE,X
    STA [DEFENSE_SHAPE+DEFENSE_LEN],X
    STA [DEFENSE_SHAPE+2*DEFENSE_LEN],X
    DEX
    BPL LoopLoadDefense

    RTS


;FUNCTION AjustDelayAliens (None):
;   Adjusts the Jump Address of the 'ALIENS_DELAY' Variable
; Taking the Position of the Object on the Screen as a Criterion,
; This Serves to Keep the Swap Time Between GRP0 and GRP1 Viable, Keeping the Positioning Aligned
;
AjustDelayAliens:       SUBROUTINE
;   Default Set of High and Low Addresses
    LDA #<DrawEnemies
    STA ALIENS_DELAY
    LDA #>DrawEnemies
    STA ALIENS_DELAY+1

    LDA ALIENS_POS
    SEC
    SBC #31
    BCC OutAjust    ; Branch if [A < 31]
;   Balance as Needed
LoopAjustDelay:
    TAX
    LDA ALIENS_DELAY
    SBC #2
    STA ALIENS_DELAY
    BCS NoPageBorrow
    DEC ALIENS_DELAY+1
    SEC

NoPageBorrow:    ; Check Carry From Low to High Addresses
    TXA
    SBC #9
    BCS LoopAjustDelay

OutAjust:
    RTS


;FUNCTION LogicAliens (None):
;   This Function Will Check Empty Side Collumns,
; If You Think It Will Adjust The Aliens' Movement Limits,
; Always Keeping The First Collumn And Line As Relative To The Movement
;
LogicAliens:            SUBROUTINE
    LDX #4
    LDA ALIENS_STAT+5
LoopCheckCollumns:           ; Check Empty Collumns
    ORA ALIENS_STAT,X
    DEX
    BPL LoopCheckCollumns
;   Checks Change From Previous State (Some Collumn Was killed in This Time Interval)
    CMP COLLUMNS_ALIVE
    BEQ SetVerticalLimit    ; If There are no Changes, Branch !
;   Backup to Memory
    STA COLLUMNS_ALIVE
    CMP #0
    BNE NoResetAliens
    JMP NewRound            ; WARNING !! Use Trick Change JSR to JMP
;   Any code entered here or below will not be executed!
NoResetAliens:
;   Prepare to Check Collumns to the Left
    ASL
    ASL
    ASL
    STA TEMP_SCORE_ATT
;   If First Collumn Exists, Branch !
    BCS CheckRightLimit
;   Move Aliens From Each Collumn Until There is at Least 1 Alien in the First Collumn (Collumn Existence Condition)
    LDA #0
RepositionAliveAliens:
    LDX #5
ShiftAliens:
    ASL ALIENS_STAT,X
    DEX
    BPL ShiftAliens
;   After Displacement Reposition the Aliens (Same Absolute Position on the Screen)
    CLC
    ADC #16
;   Continue Until the Collumn Exists
    ROL TEMP_SCORE_ATT
    BCC RepositionAliveAliens

;   Set final offset
    CLC
    ADC ALIENS_POS
    STA ALIENS_POS
    JSR AjustDelayAliens ; Ajust delay for new aliens position

;   Make a new update COLLUMNS_ALIVE
    LDX #4
    LDA ALIENS_STAT+5
LoopCheckNewCollumns:   ; Check Empty Collumns
    ORA ALIENS_STAT,X
    DEX
    BPL LoopCheckNewCollumns
    STA COLLUMNS_ALIVE

CheckRightLimit:
;   Prepare to Check Collumns to the Right
    LDA COLLUMNS_ALIVE  ; Backup to Memory Update Collumns
    AND #%00111111
    STA TEMP_SCORE_ATT
;   Standard Limit of Aliens to the Right
    LDA #[ALIENS_DR_LIMIT-16]   ; -16 because loop will always add up at least once
    CLC
;   Increases Right Limit (without the presence of Collumns in Right)
LoopBoardRightLimit:
    ADC #16
    ROR TEMP_SCORE_ATT
    BCC LoopBoardRightLimit
    STA ALIENS_R_LIMIT

;   Set the Vertical Limit (Maximum Descent of the First Row, Which is the Highest on the Screen)
SetVerticalLimit:
;   Reset Alien Line Numbers
    LDA #ALIENS_LINES
    STA ALIENS_NUM
    STA ALIENS_COUNT
;   Set Default Base Hit Y-Ground (Relative to first line)
    LDA #ALIENS_DY_LIMIT
;   Loop to Check Empty Lines Below
    LDX #0
CheckUnderLimit:
    LDY ALIENS_STAT,X           ; From the Lowest on the Screen to the Highest
    BNE NoUnderChange
;   If it does Not Exist, it Increases the Maximum Line Descent Limit
    CLC
    ADC #[ALIEN_LEN+ALIENS_INTER]
    DEC ALIENS_NUM              ; Decrement the Count of "Live" Lines
    INX
    CPX #ALIENS_LINES           ; Repeat for All Lines
    BNE CheckUnderLimit
NoUnderChange:
    STA ALIENS_Y_LIMIT
    RTS


;FUNCTION MoveSpritesAliens (None):
;   This Function Will Detect the Passage of Time Through Frame Counting,
; Making the Aliens Move Horizontally and Treating the Vertical Descent
; When It Reaches the Side Limits
;
MoveSpritesAliens:      SUBROUTINE
;   Check End Game
    LDA ALIENS_SPEED
    BEQ SetOut
;   Check Time to Move
    LDX FRAME_COUNT
    BNE SetOut
;   Reset Count
    STA FRAME_COUNT
;   Change Orientation Alien
    LDA ALIENS_MASK
    EOR #$40
    STA ALIENS_MASK
;   Shift the aliens colors at each step
    LDA ALIEN_COLOR
    CLC
    ADC #$20
    STA ALIEN_COLOR
;   Sprite Move
    LDA ALIENS_POS
    CLC
    BIT ALIENS_MASK
    BMI AliensMoveBackward
;   AliensMoveForward
    ADC #ALIENS_X_SPEED
    CMP ALIENS_R_LIMIT      ; Check Max Right limit
    BCS ReverseDirection
    JMP PosMove

AliensMoveBackward:
    ADC #[-ALIENS_X_SPEED]
    CMP #ALIENS_L_LIMIT
    BCC ReverseDirection    ; Check Max Left limit
PosMove:
    STA ALIENS_POS          ; Set Move
;   Set Delay Time for draw aliens
    JMP AjustDelayAliens    ; WARNING !! Use Trick Change JSR to JMP
;   Any code entered here or below will not be executed!
SetOut:
;   WARNING if need code here !!
    RTS

;   Handles collisions with edges, Make reverse motion
ReverseDirection:           ; Treats vertical displacement of aliens
    LDA ALIENS_SCAN
    CLC
    ADC #ALIENS_Y_SPEED
    STA ALIENS_SCAN
;   Vertical Limit Check (End of Game, Collision with Player/Ground)
    CMP ALIENS_Y_LIMIT
    BCC NoEndGame
;   Collision with player/ground
;   Landing adjustments (no bugs and flick scan on landing)
    LDA #[GROUND_SCAN-3]
    LDX ALIENS_NUM
LoopAjustEndScan:
    SBC #[ALIEN_LEN+ALIENS_INTER]
    DEX
    BNE LoopAjustEndScan
    CLC
    ADC #ALIEN_LEN

AjustEndScan:
    STA ALIENS_SCAN
;   Stop moving Sprites, game over (waits for Fire/Reset)
    LDA #0
    STA ALIENS_SPEED
    STA LIVES
    LDA #START_DELAY
    STA DEVIL_TIMER

NoEndGame:
;   Aliens direction swap
    LDA ALIENS_MASK
    EOR #$80
    STA ALIENS_MASK
    JMP CheckBaseDestroyed  ; WARNING !! Use Trick Change JSR to JMP
    ;   WARNING if need code here !!
    ; RTS


;FUNCTION ChangeAliensSpeed (None):
; Count the number of aliens defeated and compare with the table,
;to generate a compatible speed
ChangeAliensSpeed:      SUBROUTINE
;   Check the end of the game
    LDA ALIENS_SPEED
    BEQ OutChangeSpeed
    LDX #5
    LDA #0
    STA TEMP_SCORE_ATT    ; Reset Counter Aliens Alives
;   Search for dead aliens in aliens_stat
LoopLoadStat:
    LDY #6
    LDA ALIENS_STAT,X
LoopCheckAliensLive:
    ROR
;   Increases for the dead
    BCC NoAlienAlive
    INC TEMP_SCORE_ATT
NoAlienAlive:
    DEY
    BNE LoopCheckAliensLive
    DEX
    BPL LoopLoadStat

;   Compare which quantity in the table is greater,
; and get the corresponding speed
    LDA TEMP_SCORE_ATT
    LDX #[SPEED_TB_LEN-1]
LoopSpeedTable:
    CMP Dstrc_tb,X
    BCC OutLoopSpeedTable
    DEX
    BPL LoopSpeedTable
OutLoopSpeedTable:
    LDA Speed_tb,X
    STA ALIENS_SPEED

OutChangeSpeed:
    RTS


;FUNCTION SetIndexScore (None):
;   This function calculates the Index related
; to the Number0 graph, to be able to access
; them and draw them on the Score screen
;
SetIndexScore:          SUBROUTINE
    LDX #3
    LDY #6
LoopIndexScore:
    LDA SCORE_VALUE,X
;   Multiply by 5, being times 4 added to 1
    AND #$F0
    LSR
    LSR
;   Number multiplied by 4
    STA TEMP_SCORE_ATT
    LSR
    LSR
;   Adds it to itself, totaling multiplied by 5
    ; CLC   Always clear
    ADC TEMP_SCORE_ATT
    ADC #<Number0
    STA SCORE_INDEX,Y

    LDA SCORE_VALUE,X
    AND #$0F
;   Save himself
    STA TEMP_SCORE_ATT
    ASL
    ASL
;   Adds with multiplied by 4, totaling multiplied by 5
    ; CLC   Always clear
    ADC TEMP_SCORE_ATT
    ADC #<Number0
    STA SCORE_INDEX+1,Y

    DEY
    DEY
    DEX
    BPL LoopIndexScore
    RTS


;FUNCTION BuildScoreRow (None):
;   Rebuilds the row SCORE_ROW (cycling 4..0, one per frame) of the 4 score tables
; from SCORE_INDEX. Number glyphs: low nibble = normal (PF1), high nibble = mirrored (PF2)
;   Left score digits: SCORE_INDEX 4 5 0 1  /  Right score digits: SCORE_INDEX 6 7 2 3
;
BuildScoreRow:          SUBROUTINE
    LDX SCORE_ROW
    DEX
    BPL .RowOk
    LDX #4
.RowOk:
    STX SCORE_ROW
;   (POINTER_GRP),Y --> Number0 page + row + digit index (POINTER_GRP is free here)
    STX POINTER_GRP
    LDA #>Number0
    STA POINTER_GRP+1
;   PF1 left: digit 4 (high nibble) and digit 5 (low nibble)
    LDY SCORE_INDEX+4
    LDA (POINTER_GRP),Y
    ASL
    ASL
    ASL
    ASL
    STA TEMP_SCORE_ATT
    LDY SCORE_INDEX+5
    LDA (POINTER_GRP),Y
    AND #$0F
    ORA TEMP_SCORE_ATT
    STA SCORE_PF,X
;   PF2 left: digit 0 (bits 0-3) and digit 1 (bits 4-7)
    LDY SCORE_INDEX+1
    LDA (POINTER_GRP),Y
    AND #$F0
    STA TEMP_SCORE_ATT
    LDY SCORE_INDEX
    LDA (POINTER_GRP),Y
    LSR
    LSR
    LSR
    LSR
    ORA TEMP_SCORE_ATT
    STA SCORE_PF+5,X
;   PF1 right: digit 6 and digit 7
    LDY SCORE_INDEX+6
    LDA (POINTER_GRP),Y
    ASL
    ASL
    ASL
    ASL
    STA TEMP_SCORE_ATT
    LDY SCORE_INDEX+7
    LDA (POINTER_GRP),Y
    AND #$0F
    ORA TEMP_SCORE_ATT
    STA SCORE_PF+10,X
;   PF2 right: digit 2 and digit 3
    LDY SCORE_INDEX+3
    LDA (POINTER_GRP),Y
    AND #$F0
    STA TEMP_SCORE_ATT
    LDY SCORE_INDEX+2
    LDA (POINTER_GRP),Y
    LSR
    LSR
    LSR
    LSR
    ORA TEMP_SCORE_ATT
    STA SCORE_PF+15,X
    RTS


;FUNCTION CheckBaseDestroyed():
;   Checks if the final scanline of the aliens is over the defense base,
; if it is, it completely destroys the base, this guarantees the bug of the player
; being fast enough to eliminate the aliens over the base, and make the base resurrect
CheckBaseDestroyed:     SUBROUTINE
    LDX #0
    LDA #[[ALIEN_LEN+ALIENS_INTER]*ALIENS_LINES-ALIENS_INTER-1]
    SEC
    ADC ALIENS_SCAN
LoopScanAliens:
    LDY ALIENS_STAT,X
    BNE EmptyLine
    SBC #[ALIEN_LEN+ALIENS_INTER]
    INX
    CPX #ALIENS_LINES
    BNE LoopScanAliens

EmptyLine:
    CMP #[DEF_SCAN-3]
    BCC OutCheck

    LDX #[3*DEFENSE_LEN-1]
    LDA #0
LoopClearBase:
    STA DEFENSE_SHAPE,X
    DEX
    BPL LoopClearBase

OutCheck:
    RTS


;FUNCTION TryDrawMSL (None):
;   This Function activates/deactivates
; the missile (ball), based on the relative
; position of the missile in relation to the screen.
;
TryDrawMSL:             SUBROUTINE
    DEC MSL_CURRSCAN
    LDA MSL_CURRSCAN
    CMP #8
    LDA #2
    BCC DrawMSL
    LSR
DrawMSL:
    STA ENABL
OutTryMSL:
    RTS


;FUNCTION TryDrawOrChangeMSL (None):
TryDrawOrChangeMSL:     SUBROUTINE
    DEC MSL_CURRSCAN
    LDA MSL_CURRSCAN
    CMP #8
    LDA #2
    BCC DrawMSL2
    LSR
DrawMSL2:
    STA ENABL

    LDA MSL_CURRSCAN
    BPL NoNextMSL
    LDA MSL_RLTVSCAN
    BEQ NoNextMSL
    ASL ; 2x
    STA MSL_CURRSCAN
    LDA #0
    STA MSL_RLTVSCAN
NoNextMSL:
    RTS


;FUNCTION LogicMissile (None):
LogicMissile:           SUBROUTINE
;   Possible No Current Missile
    LDA #$FF
    STA MSL_CURRSCAN

;   Toggle MSL Frame
    LDA MSL_STAT
    EOR #%00000001
    STA MSL_STAT

;   Set current frame missile if one exists
    LDA MSL_STAT
    AND #%00000001
    BNE AliensFrameMSL  ; Check if it is a player missile frame

;   Player Frame
    BIT MSL_STAT
    BPL NoCurrMSL       ; Check if there is a current missile for player
;   Player MSL
    LDA MSL_SCAN
    SEC
    SBC #[MSL_SPEED]
    STA MSL_SCAN
    CMP #[MSL_SPEED+1]
;   Check top Collision
    BCS SetPlyrMSLScan
;   Top Colission
    LDA MSL_STAT
    AND #%01111111
    STA MSL_STAT
    LDA #$FF
;   No Collision
SetPlyrMSLScan:
    STA MSL_CURRSCAN    ; Player Missile Scanline Set
    LDA #0
    STA MSL_RLTVSCAN    ; No other missile in this frame (only one missile in the player's frame)
    JMP OutLogic

;   Aliens Frame
AliensFrameMSL:
    BIT MSL_STAT
    BVC NoCurrMSL       ; Check if there is a Devil shot (bit 6)
    LDA SHOT_SCAN
    STA MSL_CURRSCAN    ; Devil Shot Scanline Set
    LDA #0
    STA MSL_RLTVSCAN    ; No other missile in this frame
    JMP OutLogic
;   No Curr Missile
NoCurrMSL:
    LDA #$FF
    STA MSL_CURRSCAN
OutLogic:
;   Position the ball for the missile of this frame (Player or Devil)
    LDA MSL_STAT
    LSR
    LDA MSL_POS
    BCC SetBallPos
    LDA SHOT_XH
SetBallPos:
    LDX #4
    JMP SetHorizPos     ; WARNING !! Use Trick Change JSR to JMP


;FUNCTION LogicDevil (None):
;   Moves the Devil left and right, every DEVIL_FIRE_TIME frames
; it shoots at the player's current position, and moves the shot
;
LogicDevil:             SUBROUTINE
;   Check End Game (everything stops)
    LDA ALIENS_SPEED
    BNE DevilGameOn
    RTS
DevilGameOn:
;   Dead Devil does not move or shoot, but a shot already fired keeps going
    LDA DEVIL_MASK
    BNE DevilAlive
    JMP MoveDevilShot
DevilAlive:

;   Move one pixel every frame
    LDA DEVIL_POS
    BIT DEVIL_DIR
    BMI DevilMoveLeft
;   Move Right
    CLC
    ADC #1
    CMP #DEVIL_R_LIMIT
    BCC DevilSetPos
    LDA #$80            ; Reverse to left
    STA DEVIL_DIR
    LDA #DEVIL_R_LIMIT
    BNE DevilSetPos     ; Always branch
DevilMoveLeft:
    SEC
    SBC #1
    CMP #DEVIL_L_LIMIT
    BCS DevilSetPos
    LDA #0              ; Reverse to right
    STA DEVIL_DIR
    LDA #DEVIL_L_LIMIT
DevilSetPos:
    STA DEVIL_POS

;   Time to shoot?
DevilFireCheck:
    DEC DEVIL_TIMER
    BNE MoveDevilShot
    LDA #DEVIL_FIRE_TIME
    STA DEVIL_TIMER
;   Only one Devil shot on screen
    BIT MSL_STAT
    BVS MoveDevilShot

;   Fire: choose the shooter (twins alternate), start under it, aimed at the player
    LDA DEVIL_TWINS
    AND #3
    CMP #3
    BNE DevilSingleShooter
    LDA DEVIL_TWINS
    EOR #$80            ; Alternate
    STA DEVIL_TWINS
    BMI DevilRightShoots
    BPL DevilLeftShoots ; Always branch
DevilSingleShooter:
    CMP #2              ; Only the right one alive?
    BNE DevilLeftShoots
DevilRightShoots:
    LDA DEVIL_POS
    CLC
    ADC #[DEVIL_TWIN_DX+4]
    BNE DevilShotStart  ; Always branch
DevilLeftShoots:
    LDA DEVIL_POS
    CLC
    ADC #4              ; Center of the Devil (8 pixels)
DevilShotStart:
    STA SHOT_XH
    LDA #$80
    STA SHOT_XL         ; Half pixel, rounds to nearest
    LDA #SHOT_START_SCAN
    STA SHOT_SCAN
;   X speed = (Player X - Devil X) / 64 pixels per frame
;   The shot takes 64 frames (2.5 scanlines per frame) to reach the player row
;   9-bit signed distance (player and shooter centers), the sign comes from the carry
    LDX #0
    LDA PLAYER_POS
    CLC
    ADC #4
    SEC
    SBC SHOT_XH
    BCS DevilShotRight
    DEX                 ; Sign extension, X := $FF
DevilShotRight:
;   The shot needs ~48 frames to reach the player row (3.5 scanlines per frame), so the
; X speed is Distance / 48 pixels per frame == Distance * 5.25 in 8.8 fixed point
;   (Distance * 8 made the shot overshoot the player by 50%)
    STA TEMP_SCORE_ATT      ; D low (X = D high)
    STX SHOT_VXH
    ASL
    ROL SHOT_VXH
    ASL
    ROL SHOT_VXH            ; (SHOT_VXH:A) = 4D
    CLC
    ADC TEMP_SCORE_ATT
    STA SHOT_VXL
    TXA
    ADC SHOT_VXH
    STA SHOT_VXH            ; 5D
    TXA                     ; D / 4, arithmetic shift of (A:TEMP_SCORE_ATT)
    CMP #$80
    ROR
    ROR TEMP_SCORE_ATT
    CMP #$80
    ROR
    ROR TEMP_SCORE_ATT
    TAX
    LDA SHOT_VXL
    CLC
    ADC TEMP_SCORE_ATT
    STA SHOT_VXL
    TXA
    ADC SHOT_VXH
    STA SHOT_VXH            ; 5.25D
;   Shot active
    LDA MSL_STAT
    ORA #%01000000
    STA MSL_STAT

MoveDevilShot:
    BIT MSL_STAT
    BVC OutLogicDevil
;   X += Speed (8.8 fixed point)
    LDA SHOT_XL
    CLC
    ADC SHOT_VXL
    STA SHOT_XL
    LDA SHOT_XH
    ADC SHOT_VXH
    STA SHOT_XH
;   Y += 3 or 4 (frame parity), ~3.5 scanlines per frame (faster)
    LDA MSL_STAT
    LSR                 ; Carry := frame parity (bit 0 toggles every frame)
    LDA SHOT_SCAN
    ADC #3
    STA SHOT_SCAN
;   Shot past the player -> gone
    CMP #SHOT_END_SCAN
    BCC OutLogicDevil
    LDA MSL_STAT
    AND #%10111111
    STA MSL_STAT
OutLogicDevil:
    RTS


;FUNCTION PlayerHit (None):
;   Devil shot hit the player: one life less, the shot is gone and the round goes on.
;   Last life: game over, everything stops until Fire/Reset (ResetGame keeps the high score)
PlayerHit:              SUBROUTINE
    LDA MSL_STAT
    AND #%10111111
    STA MSL_STAT
    LDA #DEVIL_FIRE_TIME
    STA DEVIL_TIMER
    DEC LIVES
    BNE .StillAlive
    LDA #0
    STA ALIENS_SPEED
    LDA #START_DELAY
    STA DEVIL_TIMER
.StillAlive:
    RTS


;FUNCTION WaitStart (None):
;   Game stopped (LIVES = 0). Fire starts a new game, but only after it was released for
; START_DELAY frames (DEVIL_TIMER is free while the game is stopped), so a player that
; dies holding Fire sees the game over screen instead of restarting at once.
WaitStart:              SUBROUTINE
    BIT INPT4
    BPL .Pressed
    LDA DEVIL_TIMER     ; Released: count the release time
    BEQ .Out
    DEC DEVIL_TIMER
.Out:
    RTS
.Pressed:
    LDA DEVIL_TIMER
    BNE .Out            ; Not released long enough
    LDA #[LIVES_START|$80]  ; New game request, ResetGame runs in the overscan
    STA LIVES
    RTS


;FUNCTION PositionDevils (None):
;   Kept out of the VBlank code so the timed kernel keeps its addresses
PositionDevils:         SUBROUTINE
;   Twin Devils: two copies DEVIL_TWIN_DX apart while both live, else one copy
    LDX #0
    LDA DEVIL_TWINS
    AND #3
    CMP #3
    BNE DevilOneCopy
    LDX #$04            ; Two copies, wide
DevilOneCopy:
    STX NUSIZ0
    STX NUSIZ1
    LSR                 ; Carry := left Devil alive
    LDA DEVIL_POS
    BCS DevilDrawLeft
    ADC #DEVIL_TWIN_DX  ; Only the right one is left (carry clear)
DevilDrawLeft:
;   Set X-Pos of Devil (P0 and P1 overlaid), Aliens are positioned in the kernel
    PHA
    LDX #0
    JSR SetHorizPos
    PLA
    INX
    JMP SetHorizPos     ; WARNING !! Use Trick Change JSR to JMP


;FUNCTION DevilKilled (None):
;   Player missile hit the Devil: +100 points, Devil disappears until the next round
;   (Player missile already disabled by BallCollision)
DevilKilled:            SUBROUTINE
;   Which twin? With both alive, decide by the missile X
    LDA DEVIL_TWINS
    AND #3
    CMP #3
    BNE .LastDevil
    LDA MSL_POS
    SEC
    SBC DEVIL_POS
    CMP #[DEVIL_TWIN_DX/2+4]
    LDA #%11111110      ; Left one dies
    BCC .KillOne
    LDA #%11111101      ; Right one dies
.KillOne:
    AND DEVIL_TWINS
    STA DEVIL_TWINS
    JMP .DevilScore
.LastDevil:
    LDA #0
    STA DEVIL_MASK
    STA DEVIL_TWINS
.DevilScore:
    SED
    LDA SCORE_VALUE+2   ; Hundreds and thousands
    CLC
    ADC #1
    STA SCORE_VALUE+2
    CLD
    RTS


;FUNCTION DevilShotCollision (None):
;   Ball collided in the Devil frame, the ball was the Devil shot.
;   Which object was hit is known by the shot scanline:
;     Player rows       -> Player killed (restart, high score is kept)
;     Defense rows      -> Shot absorbed (defense or aliens over it)
;     Above (aliens)    -> Shot passes through
DevilShotCollision:     SUBROUTINE
    BIT MSL_STAT
    BVC OutDevilShotCollision
    LDA SHOT_SCAN
    CMP #SHOT_DEF_SCAN
    BCC OutDevilShotCollision
    CMP #SHOT_PLYR_SCAN
    BCC ShotAbsorbed
;   Low enough to touch the player: was it under the shot? (X within the player sprite)
    LDA SHOT_XH
    SEC
    SBC PLAYER_POS
    CMP #9
    BCS ShotAbsorbed
    JMP PlayerHit       ; WARNING !! Use Trick Change JSR to JMP
ShotAbsorbed:
;   Absorbed
    LDA MSL_STAT
    AND #%10111111
    STA MSL_STAT
OutDevilShotCollision:
    RTS


;=============================================================================================
;                             DATA DECLARATION
;=============================================================================================
;   Speed and Destruction Table
DefenseBitTab:          ; Bit of the defense column hit (x offset 0..7 inside a barrier)
    .BYTE $80, $40, $20, $10, $08, $04, $02, $01

LivesPF:                ; PF1 pattern for 0..3 lives (2-bit blocks with gaps)
    .BYTE %00000000, %11000000, %11011000, %11011011

Speed_tb:
    .BYTE ALS_FRAME_MOVE, 10    ; Frames per step (was 32, 16, 8, 4, 2, 1)
    .BYTE 6 , 4
    .BYTE 2 , 1
    .BYTE 0
Dstrc_tb:
    .BYTE 37, 24
    .BYTE 17, 9
    .BYTE 5 , 2
    .BYTE 1

;   Devil Sprite (Default11/12 graphics + DefaultColor11/12 colors, 16 rows each)
;   Aligned so the 4 tables (64 bytes) never cross a page inside the DrawDevil loop
    ALIGN 128
    INCLUDE "_sprite.asm"

;   Sprites Declaration
    SEG     DATA
    ORG     $FF33

Number0:
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%10100101
    .BYTE #%10100101
    .BYTE #%11100111

Number1:
    .BYTE #%11100111
    .BYTE #%01000010
    .BYTE #%01000010
    .BYTE #%01100110
    .BYTE #%01000010

Number2:
    .BYTE #%11100111
    .BYTE #%00100100
    .BYTE #%11100111
    .BYTE #%10000001
    .BYTE #%11100111

Number3:
    .BYTE #%11100111
    .BYTE #%10000001
    .BYTE #%11100111
    .BYTE #%10000001
    .BYTE #%11100111

Number4:
    .BYTE #%10000001
    .BYTE #%10000001
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%10100101

Number5:
    .BYTE #%11100111
    .BYTE #%10000001
    .BYTE #%11100111
    .BYTE #%00100100
    .BYTE #%11100111

Number6:
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%11100111
    .BYTE #%00100100
    .BYTE #%00100100

Number7:
    .BYTE #%10000001
    .BYTE #%10000001
    .BYTE #%10000001
    .BYTE #%10000001
    .BYTE #%11100111

Number8:
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%11100111

Number9:
    .BYTE #%10000001
    .BYTE #%10000001
    .BYTE #%11100111
    .BYTE #%10100101
    .BYTE #%11100111

;   Player, Aliens and Defense Sprites
SpritEmpty:
    .BYTE #0,#0,#0,#0,#0,#0,#0,#0,#0,#0

SpriteDefense:
    .BYTE #%00111100
    .BYTE #%01111110
    .BYTE #%01111110
    .BYTE #%01111110
    .BYTE #%01111110
    .BYTE #%11111111
SpritePlayer:
    .BYTE #%11111110
    .BYTE #%11111110
    .BYTE #%01111100
    .BYTE #%11111110
    .BYTE #%00111000
    .BYTE #%00111000
    .BYTE #%01111100
    .BYTE #%00111000
    .BYTE #%00111000
    .BYTE #%00010000
    .BYTE #%00010000

SpriteEnemieLine1:
    .BYTE #%11100111
    .BYTE #%01000010
    .BYTE #%01111110
    .BYTE #%01111110
    .BYTE #%01101011
    .BYTE #%00111110
    .BYTE #%10011000
    .BYTE #%10100100
    .BYTE #%01000010
    .BYTE #%00000000

SpriteEnemieLine2:
    .BYTE #%10100101
    .BYTE #%10100101
    .BYTE #%10100101
    .BYTE #%10011001
    .BYTE #%10011001
    .BYTE #%10100101
    .BYTE #%11111111
    .BYTE #%01011010
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine3:
    .BYTE #%11000011
    .BYTE #%00100100
    .BYTE #%00011000
    .BYTE #%00011000
    .BYTE #%00011000
    .BYTE #%01011010
    .BYTE #%10111101
    .BYTE #%10100101
    .BYTE #%10000001
    .BYTE #%10000001

SpriteEnemieLine4:
    .BYTE #%10000001
    .BYTE #%01000010
    .BYTE #%01000010
    .BYTE #%00100100
    .BYTE #%00100100
    .BYTE #%00111100
    .BYTE #%01111110
    .BYTE #%11101011
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine5:
    .BYTE #%01110111
    .BYTE #%01000100
    .BYTE #%01000100
    .BYTE #%01000100
    .BYTE #%01011100
    .BYTE #%11111111
    .BYTE #%11110011
    .BYTE #%11110011
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine6:
    .BYTE #%10010000
    .BYTE #%10001000
    .BYTE #%10001000
    .BYTE #%01000100
    .BYTE #%01000010
    .BYTE #%01000010
    .BYTE #%11111111
    .BYTE #%11011011
    .BYTE #%01011010
    .BYTE #%00011000

SpriteEnemieLine1_I:
    .BYTE #%11000110
    .BYTE #%01000010
    .BYTE #%01111110
    .BYTE #%01111110
    .BYTE #%01010110
    .BYTE #%01111100
    .BYTE #%00011001
    .BYTE #%00100101
    .BYTE #%01000010
    .BYTE #%10000000

SpriteEnemieLine2_I:
    .BYTE #%01000010
    .BYTE #%01011010
    .BYTE #%01011010
    .BYTE #%01011010
    .BYTE #%10011001
    .BYTE #%10100101
    .BYTE #%11111111
    .BYTE #%01011010
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine3_I:
    .BYTE #%00100100
    .BYTE #%01000010
    .BYTE #%00100100
    .BYTE #%10100101
    .BYTE #%10011001
    .BYTE #%10011001
    .BYTE #%10111101
    .BYTE #%01011010
    .BYTE #%00011000
    .BYTE #%00000000

SpriteEnemieLine4_I:
    .BYTE #%00000000
    .BYTE #%00100100
    .BYTE #%01011010
    .BYTE #%01000010
    .BYTE #%00100100
    .BYTE #%00111100
    .BYTE #%01111110
    .BYTE #%11010111
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine5_I:
    .BYTE #%11101110
    .BYTE #%00100010
    .BYTE #%00100010
    .BYTE #%00100010
    .BYTE #%00111010
    .BYTE #%11111111
    .BYTE #%11001111
    .BYTE #%11001111
    .BYTE #%01111110
    .BYTE #%00111100

SpriteEnemieLine6_I:
    .BYTE #%00001001
    .BYTE #%00010001
    .BYTE #%00010001
    .BYTE #%00100010
    .BYTE #%01000010
    .BYTE #%01000010
    .BYTE #%11111111
    .BYTE #%11011011
    .BYTE #%01111110
    .BYTE #%00011000

;   Interrupt Vector Table
    ORG $FFFA

    .WORD BootGame ; NMI
    .WORD BootGame ; EntryPoint
    .WORD BootGame ; IRQ/BRK
END

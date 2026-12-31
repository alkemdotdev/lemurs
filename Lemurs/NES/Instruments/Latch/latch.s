; Original NROM-256 NTSC diagnostic. Times include seven reset cycles.
; Only writes to $2000 and reads of $2002 during the first four samples.
.segment "HEADER"
.byte "NES",$1a,2,1,1,0
.segment "CODE"
reset:
  sei
  cld
  lda #$10
  sta $2000                   ; CPU 17, control inhibited on cold startup
  ldx #$ff
  txs
  lda $2002                   ; CPU 25
  sta $00
first:
  lda $2002                   ; CPU 32,39,...,27395 on the reference startup
  bpl first
  ; Keep the 7-cycle polling period without branching on decaying bits.
.repeat 323
  lda $2002
  sta $0a
.endrepeat
  lda $2002                   ; CPU 29662 on the reference startup
  sta $01
  lda $2002                   ; CPU 29669, across pre-render
  sta $02
.repeat 3912
  lda $2002
  sta $0a
.endrepeat
  lda $2002                   ; CPU 57060
  sta $03
  lda #$00
  sta $2000
  sta $2001
  sta $4010
  sta $4015
  lda #$40
  sta $4017
  jsr blank
  jsr blank
  ; Equal short retention intervals. First pair lies wholly within vblank.
  jsr short
  sta $04
  jsr blank
  ; Second pair crosses the 241:1 + 20 lines boundary (~2273 CPU cycles).
  .repeat 1080
    nop
  .endrepeat
  jsr short
  sta $05
  ; Load P with both non-flags clear via PLP and via RTI, then observe PHP.
  lda #$04
  pha
  plp
  php
  pla
  sta $06
  lda #>back
  pha
  lda #<back
  pha
  lda #$04
  pha
  rti
back:
  php
  pla
  sta $07
  ldx #5
mask:
  lda $00,x
  and #$10
  sta $00,x
  dex
  bpl mask

  ; Rendering stays off until all eight readings are final.
  lda #$3f
  sta $2006
  lda #0
  sta $2006
  ldx #0
palette:
  lda colors,x
  sta $2007
  inx
  cpx #12
  bne palette

  ; Clear the nametable. Each attribute byte covers a 4 by 4 tile block.
  lda #$20
  sta $2006
  lda #0
  sta $2006
  ldx #4
  ldy #0
  lda #32
clear:
  sta $2007
  iny
  bne clear
  dex
  bne clear
  lda #$23
  sta $2006
  lda #$c0
  sta $2006
  ldx #0
attribute:
  lda #0
  cpx #8
  bcc paint
  lda #$55                    ; title band
  cpx #16
  bcc paint
  txa
  and #7
  cmp #5                      ; column of hexadecimal readings
  beq value
  lda #0
  beq paint
value:
  lda #$aa
paint:
  sta $2007
  inx
  cpx #64
  bne attribute

  lda #$20
  sta $2006
  lda #$87
  sta $2006
  ldx #0
title:
  lda heading,x
  sta $2007
  inx
  cpx #headingEnd-heading
  bne title
  ldx #0
row:
  lda rowhi,x
  sta $2006
  lda rowlo,x
  sta $2006
  ldy labelOffsets,x
.repeat 10
  lda labels,y
  sta $2007
  iny
.endrepeat
  lda $00,x
  lsr
  lsr
  lsr
  lsr
  tay
  lda digits,y
  sta $2007
  lda $00,x
  and #15
  tay
  lda digits,y
  sta $2007
  inx
  cpx #8
  bne row
  jsr blank
  lda #0
  sta $2005
  sta $2005
  lda #$0a
  sta $2001
done:
  jmp done

short:
  lda #$10
  sta $2002                   ; the read-only port still drives the I/O latch
  .repeat 98
    nop
  .endrepeat
  lda $2002                   ; 200 CPU cycles later
  rts
blank:
  bit $2002
  bpl blank
  rts
handler:
  rti

colors: .byte $0f,$30,$00,$00, $0f,$2c,$00,$00, $0f,$28,$00,$00
heading: .byte "NTSC NES LATCH V1"
headingEnd:
labels: .byte "BOOT      ","PRE       ","POST      ","LATE      "
        .byte "SAME      ","CROSS     ","PLP       ","RTI       "
digits: .byte "0123456789ABCDEF"
labelOffsets: .byte 0,10,20,30,40,50,60,70
rowhi: .byte $21,$21,$21,$21,$22,$22,$22,$23
rowlo: .byte $0a,$4a,$8a,$ca,$2a,$6a,$ca,$0a
.segment "VECTORS"
.word handler,reset,handler

; Original 5 by 7 uppercase font. ASCII tile numbers, low plane only.
.segment "CHR"
font:
.macro glyph code,r1,r2,r3,r4,r5,r6,r7
  .res code*16 - (* - font), 0
  .byte r1*4,r2*4,r3*4,r4*4,r5*4,r6*4,r7*4
.endmacro
glyph '0',14,17,19,21,25,17,14
glyph '1',4,12,4,4,4,4,14
glyph '2',14,17,1,2,4,8,31
glyph '3',30,1,1,14,1,1,30
glyph '4',2,6,10,18,31,2,2
glyph '5',31,16,16,30,1,1,30
glyph '6',14,16,16,30,17,17,14
glyph '7',31,1,2,4,8,8,8
glyph '8',14,17,17,14,17,17,14
glyph '9',14,17,17,15,1,1,14
glyph 'A',14,17,17,31,17,17,17
glyph 'B',30,17,17,30,17,17,30
glyph 'C',14,17,16,16,16,17,14
glyph 'D',30,17,17,17,17,17,30
glyph 'E',31,16,16,30,16,16,31
glyph 'F',31,16,16,30,16,16,16
glyph 'H',17,17,17,31,17,17,17
glyph 'I',14,4,4,4,4,4,14
glyph 'L',16,16,16,16,16,16,31
glyph 'M',17,27,21,21,17,17,17
glyph 'N',17,25,25,21,19,19,17
glyph 'O',14,17,17,17,17,17,14
glyph 'P',30,17,17,30,16,16,16
glyph 'R',30,17,17,30,20,18,17
glyph 'S',15,16,16,14,1,1,30
glyph 'T',31,4,4,4,4,4,4
glyph 'V',17,17,17,17,17,10,4

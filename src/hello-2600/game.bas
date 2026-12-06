 rem ───────────────────────────────────────────────────────
 rem hello-2600 — minimal batari Basic demo for the AGSP
 rem
 rem What it does: cycles the background colour on every frame,
 rem proving the core compiles and runs correctly.
 rem
 rem Build:  make rom-2600 SRC=src/hello-2600/game.bas
 rem Output: src/hello-2600/game.bas.bin  (4 KB, rename to .a26 for Stella)
 rem
 rem Test on macOS: open -a Stella src/hello-2600/game.bas.bin
 rem Test in VNC:   stella /workspace/src/hello-2600/game.bas.bin
 rem ───────────────────────────────────────────────────────

 set smartbranching on

main
 COLUBK = COLUBK + 2
 drawscreen
 goto main

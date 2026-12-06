/*
 * hero_smash_libretro.c  —  Hero Smash
 *
 * A two-player casino brawler for the Atari Gamestation Pro.
 *
 * Platform:  Rockchip RK3032, ARMv7 hard-float, Linux 4.4.194
 * Display:   1280 × 720 (720p), software-rendered RGB565 framebuffer
 *            — the highest resolution available on the AGSP HDMI output.
 * Input:     Two libretro joypads (AGSP wireless controllers)
 * Runtime:   RetroArch + libretro API (.so loaded via start_local_sd.sh)
 *
 * Gameplay:
 *   Two heroes chase each other around a casino floor. When within
 *   PROXIMITY_RANGE pixels the active player can throw an alcoholic drink.
 *   Each hit raises the target's drunk level. The drunker a hero gets,
 *   the less reliable their movement becomes (inputs are randomly corrupted).
 *   When a hero hits 100% drunk they "smash" (fall down) for FALL_DURATION
 *   frames; the opposing player scores a point. First to WIN_SCORE wins.
 *
 * Build (from inside the dev container):
 *   make                 ->  hero_smash_libretro.so   (ARMv7, for the device)
 *   make display         ->  hero_smash_libretro_arm64.so  (native, for display container)
 *
 * Deploy:
 *   cp hero_smash_libretro.so /sdcard/cores/
 *   # Add a games.ini entry with game_type pointing to this core
 *
 * See docs/hero-smash-dev-notes.md for rendering, flicker, and performance notes.
 */

#include <libretro.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

/* ── 1. Constants ────────────────────────────────────────────────────────── */

/* Display — 1280×720 is the AGSP's native HDMI resolution (DRM/KMS).        */
/* Never exceed this; RetroArch hands the buffer to the DRM plane directly.   */
#define FB_W            1280
#define FB_H            720
#define FB_PITCH        (FB_W * (int)sizeof(uint16_t))

/* Timing */
#define TARGET_FPS      60.0
#define AUDIO_HZ        44100.0
/* ceil(44100/60) — must provide this many stereo sample pairs every frame.   */
#define SPF             735

/* Play-area bounds (HUD occupies the top 60 rows) */
#define GAME_Y0         60
#define GAME_X0         10
#define GAME_X1         (FB_W - 11)   /* exclusive */
#define GAME_Y1         (FB_H - 10)   /* exclusive */

/* Gameplay tuning */
#define WIN_SCORE           3
#define PROXIMITY_RANGE     220   /* px: must be this close to throw        */
#define THROW_SPEED         10    /* px/frame                                */
#define THROW_COOLDOWN      45    /* frames between throws per player        */
#define HIT_DRUNK_GAIN      0.28f /* drunk added per hit (0.0–1.0 scale)    */
#define DRUNK_DECAY         (1.0f / (40.0f * 60.0f))  /* ~40 s to sober up  */
#define FALL_DURATION       180   /* frames down when smashed (3 s)          */
#define MAX_DRINKS          4     /* simultaneous live projectiles per player */
/*
 * Sprite sizes at 1280×720: anything under ~32px is invisible at typical
 * viewing distance. 20×28 was too small — the player was 1.5% of screen width.
 * 36×52 is comfortably visible. Drinks must also be large enough to track.
 */
#define PLAYER_W            36    /* collision width  (px)                   */
#define PLAYER_H            52    /* collision height (px)                   */
#define DRINK_W             16
#define DRINK_H             18
#define PLAYER_SPEED        3     /* px/frame sober                          */
#define PLAYER_SPEED_DRUNK  2     /* px/frame drunk >60%                     */
#define CELEBRATE_DURATION  150   /* 2.5 s victory dance before position reset */
#define MENU_MOVE_CD        15    /* frames between menu nav moves */

/* ── 2. RGB565 color macro ───────────────────────────────────────────────── */
/* R=5 bits [15:11], G=6 bits [10:5], B=5 bits [4:0]                        */
#define C(r,g,b) \
    ((uint16_t)((((uint16_t)(r) & 0xF8u) << 8) | \
                (((uint16_t)(g) & 0xFCu) << 3) | \
                 ((uint16_t)(b) >> 3)))

/* ── 3. Palette ──────────────────────────────────────────────────────────── */
#define COL_BLACK       C(  0,  0,  0)
#define COL_WHITE       C(255,255,255)
#define COL_P1_BODY     C( 40,100,220)   /* blue hero */
#define COL_P1_DARK     C( 20, 50,140)
#define COL_P2_BODY     C(220, 40, 60)   /* red hero  */
#define COL_P2_DARK     C(140, 20, 30)
#define COL_SKIN        C(240,195,145)
#define COL_HAIR1       C( 30, 20, 10)   /* dark hair */
#define COL_HAIR2       C( 90, 55, 20)   /* brown hair */
#define COL_GOLD        C(220,180, 20)
#define COL_FLOOR_A     C( 20, 90, 25)   /* casino carpet dark  */
#define COL_FLOOR_B     C( 15, 68, 20)   /* casino carpet light */
#define COL_FELT        C( 10,120, 30)   /* table felt */
#define COL_FELT_D      C(  5, 80, 15)
#define COL_WOOD        C(130, 80, 25)
#define COL_WOOD_D      C( 80, 45, 10)
#define COL_SLOT_GRAY   C(130,130,140)
#define COL_SLOT_HI     C(200,200,210)
#define COL_REEL_R      C(220, 30, 30)
#define COL_REEL_Y      C(240,200, 20)
#define COL_REEL_G      C( 30,180, 30)
#define COL_DRINK_A     C( 80,180,255)
#define COL_DRINK_B     C( 40,120,200)
#define COL_HUD_BG      C( 10, 10, 22)
#define COL_DRUNK_G     C( 60,220, 60)
#define COL_DRUNK_O     C(230,160, 20)
#define COL_DRUNK_R     C(230, 30, 20)
#define COL_GRAY        C(120,120,120)
#define COL_DARKGRAY    C( 50, 50, 55)
#define COL_YELLOW      C(255,220,  0)
#define COL_GREEN       C( 60,220, 60)
#define COL_ORANGE      C(255,128,   0)   /* title "HERO" */
#define COL_PURPLE      C(160, 50, 220)   /* title "SMASH" */
#define COL_BORDER      C(140, 20, 30)   /* casino red border */
#define COL_ROULETTE    C(100, 20, 20)   /* roulette wheel rim */

/* ── 4. 8×8 Bitmap Font ──────────────────────────────────────────────────── */
/* Characters 0x20 (space) through 0x5F ('_'): 64 entries, 8 bytes each.     */
/* Row 0 = topmost row. Bit 7 of each byte = leftmost pixel.                  */
static const uint8_t FONT8[64][8] = {
/* 0x20 ' ' */ {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00},
/* 0x21 '!' */ {0x18,0x18,0x18,0x18,0x00,0x00,0x18,0x00},
/* 0x22 '"' */ {0x6C,0x6C,0x24,0x00,0x00,0x00,0x00,0x00},
/* 0x23 '#' */ {0x6C,0x6C,0xFE,0x6C,0xFE,0x6C,0x6C,0x00},
/* 0x24 '$' */ {0x18,0x3E,0x60,0x3C,0x06,0x7C,0x18,0x00},
/* 0x25 '%' */ {0xC4,0xCC,0x18,0x30,0x66,0xC6,0x00,0x00},
/* 0x26 '&' */ {0x38,0x6C,0x68,0x36,0xDC,0xCC,0x76,0x00},
/* 0x27 '\''*/ {0x18,0x18,0x10,0x00,0x00,0x00,0x00,0x00},
/* 0x28 '(' */ {0x0C,0x18,0x30,0x30,0x30,0x18,0x0C,0x00},
/* 0x29 ')' */ {0x30,0x18,0x0C,0x0C,0x0C,0x18,0x30,0x00},
/* 0x2A '*' */ {0x00,0x66,0x3C,0xFF,0x3C,0x66,0x00,0x00},
/* 0x2B '+' */ {0x00,0x18,0x18,0x7E,0x18,0x18,0x00,0x00},
/* 0x2C ',' */ {0x00,0x00,0x00,0x00,0x18,0x18,0x10,0x00},
/* 0x2D '-' */ {0x00,0x00,0x00,0x7E,0x00,0x00,0x00,0x00},
/* 0x2E '.' */ {0x00,0x00,0x00,0x00,0x00,0x18,0x18,0x00},
/* 0x2F '/' */ {0x02,0x06,0x0C,0x18,0x30,0x60,0xC0,0x00},
/* 0x30 '0' */ {0x38,0x6C,0xC6,0xC6,0xC6,0x6C,0x38,0x00},
/* 0x31 '1' */ {0x18,0x38,0x18,0x18,0x18,0x18,0x7E,0x00},
/* 0x32 '2' */ {0x7C,0xC6,0x06,0x1C,0x30,0x60,0xFE,0x00},
/* 0x33 '3' */ {0x7C,0xC6,0x06,0x3C,0x06,0xC6,0x7C,0x00},
/* 0x34 '4' */ {0x0E,0x1E,0x36,0x66,0xFE,0x06,0x0E,0x00},
/* 0x35 '5' */ {0xFE,0xC0,0xC0,0xFC,0x06,0xC6,0x7C,0x00},
/* 0x36 '6' */ {0x3C,0x60,0xC0,0xFC,0xC6,0xC6,0x7C,0x00},
/* 0x37 '7' */ {0xFE,0xC6,0x0C,0x18,0x30,0x30,0x30,0x00},
/* 0x38 '8' */ {0x7C,0xC6,0xC6,0x7C,0xC6,0xC6,0x7C,0x00},
/* 0x39 '9' */ {0x7C,0xC6,0xC6,0x7E,0x06,0x0C,0x78,0x00},
/* 0x3A ':' */ {0x00,0x18,0x18,0x00,0x18,0x18,0x00,0x00},
/* 0x3B ';' */ {0x00,0x18,0x18,0x00,0x18,0x18,0x10,0x00},
/* 0x3C '<' */ {0x06,0x0C,0x18,0x30,0x18,0x0C,0x06,0x00},
/* 0x3D '=' */ {0x00,0x00,0x7E,0x00,0x7E,0x00,0x00,0x00},
/* 0x3E '>' */ {0x60,0x30,0x18,0x0C,0x18,0x30,0x60,0x00},
/* 0x3F '?' */ {0x7C,0xC6,0x0C,0x18,0x18,0x00,0x18,0x00},
/* 0x40 '@' */ {0x7C,0xC6,0xDE,0xDE,0xDC,0xC0,0x7C,0x00},
/* 0x41 'A' */ {0x10,0x38,0x6C,0xC6,0xFE,0xC6,0xC6,0x00},
/* 0x42 'B' */ {0xFC,0xC6,0xC6,0xFC,0xC6,0xC6,0xFC,0x00},
/* 0x43 'C' */ {0x7C,0xC6,0xC0,0xC0,0xC0,0xC6,0x7C,0x00},
/* 0x44 'D' */ {0xF8,0xCC,0xC6,0xC6,0xC6,0xCC,0xF8,0x00},
/* 0x45 'E' */ {0xFE,0xC0,0xC0,0xF8,0xC0,0xC0,0xFE,0x00},
/* 0x46 'F' */ {0xFE,0xC0,0xC0,0xF8,0xC0,0xC0,0xC0,0x00},
/* 0x47 'G' */ {0x7C,0xC6,0xC0,0xCE,0xC6,0xC6,0x7E,0x00},
/* 0x48 'H' */ {0xC6,0xC6,0xC6,0xFE,0xC6,0xC6,0xC6,0x00},
/* 0x49 'I' */ {0x7E,0x18,0x18,0x18,0x18,0x18,0x7E,0x00},
/* 0x4A 'J' */ {0x1E,0x06,0x06,0x06,0xC6,0xC6,0x7C,0x00},
/* 0x4B 'K' */ {0xC6,0xCC,0xD8,0xF0,0xD8,0xCC,0xC6,0x00},
/* 0x4C 'L' */ {0xC0,0xC0,0xC0,0xC0,0xC0,0xC0,0xFE,0x00},
/* 0x4D 'M' */ {0xC6,0xEE,0xFE,0xFE,0xD6,0xC6,0xC6,0x00},
/* 0x4E 'N' */ {0xC6,0xE6,0xF6,0xDE,0xCE,0xC6,0xC6,0x00},
/* 0x4F 'O' */ {0x7C,0xC6,0xC6,0xC6,0xC6,0xC6,0x7C,0x00},
/* 0x50 'P' */ {0xFC,0xC6,0xC6,0xFC,0xC0,0xC0,0xC0,0x00},
/* 0x51 'Q' */ {0x7C,0xC6,0xC6,0xC6,0xD6,0xCC,0x76,0x00},
/* 0x52 'R' */ {0xFC,0xC6,0xC6,0xFC,0xD8,0xCC,0xC6,0x00},
/* 0x53 'S' */ {0x7C,0xC6,0xC0,0x7C,0x06,0xC6,0x7C,0x00},
/* 0x54 'T' */ {0xFF,0x18,0x18,0x18,0x18,0x18,0x18,0x00},
/* 0x55 'U' */ {0xC6,0xC6,0xC6,0xC6,0xC6,0xC6,0x7C,0x00},
/* 0x56 'V' */ {0xC6,0xC6,0xC6,0xC6,0xC6,0x6C,0x38,0x00},
/* 0x57 'W' */ {0xC6,0xC6,0xC6,0xD6,0xFE,0xEE,0xC6,0x00},
/* 0x58 'X' */ {0xC6,0xC6,0x6C,0x38,0x6C,0xC6,0xC6,0x00},
/* 0x59 'Y' */ {0xCC,0xCC,0xCC,0x78,0x30,0x30,0x30,0x00},
/* 0x5A 'Z' */ {0xFE,0x06,0x0C,0x18,0x30,0x60,0xFE,0x00},
/* 0x5B '[' */ {0x3C,0x30,0x30,0x30,0x30,0x30,0x3C,0x00},
/* 0x5C '\'*/ {0xC0,0x60,0x30,0x18,0x0C,0x06,0x03,0x00},
/* 0x5D ']' */ {0x3C,0x0C,0x0C,0x0C,0x0C,0x0C,0x3C,0x00},
/* 0x5E '^' */ {0x10,0x38,0x6C,0xC6,0x00,0x00,0x00,0x00},
/* 0x5F '_' */ {0x00,0x00,0x00,0x00,0x00,0x00,0x00,0xFF},
};

/* ── 5. Types ─────────────────────────────────────────────────────────────── */

typedef enum {
    OBS_SLOT_MACHINE,
    OBS_TABLE,
    OBS_BAR_COUNTER,
} ObsType;

typedef struct {
    int     x, y, w, h;
    ObsType type;
} Obstacle;

typedef struct {
    int  x, y;         /* top-left position */
    int  vx, vy;       /* velocity (px/frame) */
    bool active;
    int  owner;        /* which player threw this */
} Drink;

typedef struct {
    int   x, y;              /* top-left of sprite */
    int   score;
    float drunk;             /* 0.0–1.0 */
    float drunk_wave;        /* sine phase for visual stagger */
    int   throw_cd;          /* frames until can throw again */
    bool  fallen;            /* smashed, cannot act */
    int   fall_timer;        /* frames remaining while down */
    uint32_t rng;            /* per-player LCG state */
    bool  facing_right;
    int   walk_frame;        /* 0 or 1, for leg animation */
    int   walk_timer;        /* frames until next walk_frame toggle */
} Player;

typedef enum {
    SND_NONE, SND_THROW, SND_HIT, SND_SCORE, SND_WIN,
} SoundType;

typedef struct {
    SoundType type;
    int age;        /* frames elapsed */
    int duration;   /* total frames */
} Sound;

typedef enum { MODE_2P = 0, MODE_1P = 1 } GameMode;
typedef enum { SKILL_UGL = 0, SKILL_CB = 1, SKILL_HERO = 2 } SkillLevel;
/* SKILL_UGL  = Casual Sipper      (novice)
 * SKILL_CB   = Community Builder  (intermediate)
 * SKILL_HERO = Hero               (expert) */

typedef enum {
    GSTATE_TITLE,
    GSTATE_MODE_SELECT,
    GSTATE_SKILL_SELECT,
    GSTATE_PLAY,
    GSTATE_CELEBRATE,
    GSTATE_WIN,
} GameState;

/* ── 6. Static globals ────────────────────────────────────────────────────── */

/*
 * Framebuffer: 1280 × 720 × 2 bytes = 1,843,200 bytes (~1.76 MB).
 * Declared static so it goes into BSS — no stack allocation, no malloc needed.
 * BSS in a shared library is backed by anonymous pages; zero at load time.
 */
static uint16_t fb[FB_W * FB_H];

#define MAX_OBS 20
static Obstacle obs[MAX_OBS];
static int      num_obs;

static Player   players[2];
static Drink    drinks[2][MAX_DRINKS];

static GameState gstate;
static int       winner;        /* 0 or 1 */
static int       blink_timer;
static int       win_timer;

static Sound     cur_sound;
static float     audio_phase;   /* synthesiser phase accumulator */

static GameMode   game_mode;
static SkillLevel skill_level;
static int        celebrate_player;  /* which player scored */
static int        celebrate_timer;
static int        menu_sel;          /* current menu option index */
static int        menu_move_cd;      /* nav debounce countdown */
static int        ai_think_cd;       /* AI re-evaluate cooldown */
static int        ai_mv_x, ai_mv_y;  /* AI current direction */

/* LibRetro callbacks — set during retro_set_*() calls */
static retro_environment_t         environ_cb;
static retro_video_refresh_t       video_cb;
static retro_audio_sample_batch_t  audio_batch_cb;
static retro_input_poll_t          input_poll_cb;
static retro_input_state_t         input_cb;
static retro_log_printf_t          log_cb;

/* ── 7. LCG random ────────────────────────────────────────────────────────── */
/* Simple Numerical Recipes LCG — fast, deterministic, good enough for games. */
static inline uint32_t lcg_next(uint32_t *s) {
    *s = *s * 1664525u + 1013904223u;
    return *s;
}

/* ── 8. Drawing primitives ────────────────────────────────────────────────── */

static inline void fb_set(int x, int y, uint16_t c) {
    if ((unsigned)x < (unsigned)FB_W && (unsigned)y < (unsigned)FB_H)
        fb[y * FB_W + x] = c;
}

/*
 * fb_rect — clipped filled rectangle.
 *
 * FLICKER NOTE: This is the only way pixels are written to the framebuffer.
 * All rendering for a frame must complete before video_cb() is called.
 * Never call video_cb() mid-render; that exposes a partially-drawn frame and
 * causes a visible torn/flickering frame on the AGSP's DRM page-flip.
 */
static void fb_rect(int x, int y, int w, int h, uint16_t c) {
    int x1 = x < 0      ? 0      : x;
    int y1 = y < 0      ? 0      : y;
    int x2 = x + w > FB_W ? FB_W : x + w;
    int y2 = y + h > FB_H ? FB_H : y + h;
    for (int py = y1; py < y2; py++) {
        uint16_t *row = &fb[py * FB_W];
        for (int px = x1; px < x2; px++)
            row[px] = c;
    }
}

static void fb_rect_outline(int x, int y, int w, int h, uint16_t c) {
    fb_rect(x,       y,       w, 1, c);
    fb_rect(x,       y+h-1,   w, 1, c);
    fb_rect(x,       y,       1, h, c);
    fb_rect(x+w-1,   y,       1, h, c);
}

/* Filled circle using midpoint scanline approach */
static void fb_circle(int cx, int cy, int r, uint16_t c) {
    for (int dy = -r; dy <= r; dy++) {
        int xext = (int)sqrtf((float)(r*r - dy*dy));
        fb_rect(cx - xext, cy + dy, xext * 2 + 1, 1, c);
    }
}

static void fb_circle_outline(int cx, int cy, int r, uint16_t c) {
    int x = 0, y = r, d = 1 - r;
    while (x <= y) {
        fb_set(cx+x, cy+y, c); fb_set(cx-x, cy+y, c);
        fb_set(cx+x, cy-y, c); fb_set(cx-x, cy-y, c);
        fb_set(cx+y, cy+x, c); fb_set(cx-y, cy+x, c);
        fb_set(cx+y, cy-x, c); fb_set(cx-y, cy-x, c);
        if (d < 0) d += 2*x + 3; else { d += 2*(x-y) + 5; y--; }
        x++;
    }
}

/*
 * fb_char — render one 8×8 font character at (x,y) with pixel scale factor.
 * Scale 2 → 16×16 character on screen (readable at 1280×720).
 */
static void fb_char(int x, int y, char ch, uint16_t fg, int scale) {
    int idx = (int)(unsigned char)ch - 0x20;
    if (idx < 0 || idx >= 64) idx = 0; /* unknown char → space */
    for (int row = 0; row < 8; row++) {
        uint8_t bits = FONT8[idx][row];
        for (int col = 0; col < 8; col++) {
            if (bits & (0x80u >> col))
                fb_rect(x + col*scale, y + row*scale, scale, scale, fg);
        }
    }
}

static void fb_text(int x, int y, const char *s, uint16_t fg, int scale) {
    int cx = x;
    while (*s) {
        fb_char(cx, y, *s, fg, scale);
        cx += (8 + 1) * scale;
        s++;
    }
}

/* Text width in pixels for centering */
static int text_width(const char *s, int scale) {
    int len = 0;
    while (*s++) len++;
    return len * (8 + 1) * scale;
}

/* ── 9. Casino map rendering ──────────────────────────────────────────────── */

static void map_init(void) {
    num_obs = 0;

    /* Bar counter — runs along the top of the play area.
     * Has a 160px gap in the center so players can reach the top wall area. */
    obs[num_obs++] = (Obstacle){GAME_X0,    GAME_Y0,     540, 55, OBS_BAR_COUNTER};
    obs[num_obs++] = (Obstacle){740,         GAME_Y0,     540, 55, OBS_BAR_COUNTER};

    /* Slot machines — left wall, 4 units */
    obs[num_obs++] = (Obstacle){GAME_X0,  90,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X0, 210,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X0, 440,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X0, 560,  60,  90, OBS_SLOT_MACHINE};

    /* Slot machines — right wall, 4 units */
    obs[num_obs++] = (Obstacle){GAME_X1-60,  90,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X1-60, 210,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X1-60, 440,  60,  90, OBS_SLOT_MACHINE};
    obs[num_obs++] = (Obstacle){GAME_X1-60, 560,  60,  90, OBS_SLOT_MACHINE};

    /* Blackjack table — left center */
    obs[num_obs++] = (Obstacle){190, 190, 310, 150, OBS_TABLE};

    /* Roulette table — right center */
    obs[num_obs++] = (Obstacle){780, 190, 310, 150, OBS_TABLE};

    /* Craps table — bottom center */
    obs[num_obs++] = (Obstacle){370, 450, 540, 140, OBS_TABLE};
}

static void draw_slot_machine(const Obstacle *o) {
    /* Cabinet */
    fb_rect(o->x, o->y, o->w, o->h, COL_SLOT_GRAY);
    fb_rect_outline(o->x, o->y, o->w, o->h, COL_SLOT_HI);
    /* Screen area */
    int sx = o->x + 8, sy = o->y + 10, sw = o->w - 16, sh = 36;
    fb_rect(sx, sy, sw, sh, COL_BLACK);
    /* Three reels */
    int rw = sw / 3 - 2;
    fb_rect(sx+2,         sy+4, rw, sh-8, COL_REEL_R);
    fb_rect(sx+2+(rw+2),  sy+4, rw, sh-8, COL_REEL_Y);
    fb_rect(sx+2+(rw+2)*2,sy+4, rw, sh-8, COL_REEL_G);
    /* Coin slot */
    fb_rect(o->x + o->w/2 - 8, o->y + o->h - 14, 16, 6, COL_DARKGRAY);
    /* Button */
    fb_circle(o->x + o->w - 10, o->y + o->h - 20, 6, COL_REEL_R);
}

static void draw_table(const Obstacle *o) {
    /* Felt surface */
    fb_rect(o->x, o->y, o->w, o->h, COL_FELT);
    fb_rect_outline(o->x, o->y, o->w, o->h, COL_GOLD);
    /* Inner border line */
    fb_rect_outline(o->x+5, o->y+5, o->w-10, o->h-10, COL_FELT_D);
    /* Center diamond/marking */
    int cx = o->x + o->w/2, cy = o->y + o->h/2;
    fb_circle(cx, cy, 18, COL_FELT_D);
    fb_circle_outline(cx, cy, 18, COL_GOLD);
}

static void draw_bar_counter(const Obstacle *o) {
    fb_rect(o->x, o->y, o->w, o->h, COL_WOOD);
    fb_rect_outline(o->x, o->y, o->w, o->h, COL_GOLD);
    /* Bar top surface highlight */
    fb_rect(o->x+3, o->y+3, o->w-6, 6, COL_WOOD_D);
    /* Glasses on bar — decorative */
    for (int i = 0; i < 6; i++) {
        int gx = o->x + 20 + i * (o->w / 7);
        fb_rect(gx, o->y + 14, 10, 20, COL_DRINK_A);
        fb_rect(gx+2, o->y + 15, 6, 16, COL_DRINK_B);
    }
}

/*
 * draw_map — renders the full casino environment each frame.
 *
 * We draw bottom-up (background, then objects, then players on top)
 * using the painter's algorithm. This is the primary flicker-prevention
 * strategy: every pixel is determined exactly once per frame, in Z order.
 */
static void draw_map(void) {
    /* Checkerboard carpet tiles — 40×40 px */
    for (int ty = GAME_Y0; ty < FB_H; ty += 40) {
        for (int tx = 0; tx < FB_W; tx += 40) {
            uint16_t col = (((tx/40) + (ty/40)) & 1) ? COL_FLOOR_A : COL_FLOOR_B;
            fb_rect(tx, ty, 40, 40, col);
        }
    }
    /* Red border stripe along game area edges */
    fb_rect(0,         GAME_Y0, FB_W,  5, COL_BORDER);
    fb_rect(0,         GAME_Y0, 5,     FB_H - GAME_Y0, COL_BORDER);
    fb_rect(FB_W - 5,  GAME_Y0, 5,     FB_H - GAME_Y0, COL_BORDER);
    fb_rect(0,         FB_H-5,  FB_W,  5, COL_BORDER);

    /* Roulette wheel — centred inside the roulette table obstacle (780,190,310,150).
     * Table centre = (935, 265). Radius 45 keeps it within table bounds (265+45=310 < 340). */
    fb_circle(935, 265, 45, COL_ROULETTE);
    fb_circle(935, 265, 36, COL_BLACK);
    fb_circle(935, 265, 14, COL_GOLD);
    fb_circle_outline(935, 265, 45, COL_GOLD);
    for (int a = 0; a < 8; a++) {
        float ang = a * 3.14159f / 4.0f;
        int rx1 = 935 + (int)(14.0f * cosf(ang));
        int ry1 = 265 + (int)(14.0f * sinf(ang));
        int rx2 = 935 + (int)(36.0f * cosf(ang));
        int ry2 = 265 + (int)(36.0f * sinf(ang));
        fb_rect(rx1 < rx2 ? rx1 : rx2, ry1 < ry2 ? ry1 : ry2,
                abs(rx2-rx1)+2, abs(ry2-ry1)+2, COL_GOLD);
    }

    /* Render obstacles */
    for (int i = 0; i < num_obs; i++) {
        const Obstacle *o = &obs[i];
        switch (o->type) {
            case OBS_SLOT_MACHINE:  draw_slot_machine(o); break;
            case OBS_TABLE:         draw_table(o);         break;
            case OBS_BAR_COUNTER:   draw_bar_counter(o);   break;
        }
    }
}

/* ── 10. Player rendering ─────────────────────────────────────────────────── */

/*
 * draw_player — composite rectangle sprite for a hero character.
 *
 * Both heroes are drawn using the same procedure with different colors.
 * The sprite is a 20×28 pixel bounding box made of several fb_rect calls.
 *
 * FLICKER NOTE: There are no hardware sprites on the RK3032. Every pixel
 * is software-blitted. The background is redrawn in full before this is
 * called, so there is no erase-then-draw artifact. If you ever switch to
 * dirty-rect optimization, make sure the background tile beneath the old
 * player position is redrawn before drawing the player at the new position.
 */
static void draw_player_upright(int x, int y, int player_idx, int walk_frame,
                                float drunk_wave, bool is_drunk) {
    uint16_t body  = player_idx == 0 ? COL_P1_BODY : COL_P2_BODY;
    uint16_t dark  = player_idx == 0 ? COL_P1_DARK : COL_P2_DARK;
    uint16_t hair  = player_idx == 0 ? COL_HAIR1   : COL_HAIR2;
    /* Shadow color — dark tint of the player's color for ground indicator */
    uint16_t shad  = player_idx == 0 ? C(0, 40, 110) : C(110, 0, 20);

    /*
     * Team-colour solid background — drawn first, before all character
     * details. This guarantees the sprite is visible regardless of display
     * scale, aspect-ratio padding, or overscan. Character rectangles are
     * drawn on top; the team colour shows through any visual gaps.
     *
     * Visibility note: at 1280×720 anything under ~36px wide is very hard
     * to see. This solid background makes the player a large coloured block
     * that's immediately readable even at reduced VNC resolution.
     */
    fb_rect(x, y, PLAYER_W, PLAYER_H, body);

    /* Drunk stagger: offset top of body by sine wave */
    int lean = is_drunk ? (int)(sinf(drunk_wave) * 6.0f) : 0;

    /* Ground shadow */
    fb_circle(x + 18, y + PLAYER_H + 3, 16, shad);

    /* Head (18×18, centered in 36px width) */
    fb_rect(x + 9  + lean, y,       18, 18, COL_SKIN);
    fb_rect(x + 9  + lean, y,       18,  6, hair);    /* hair top */
    /* Eyes (3×3 each) */
    fb_rect(x + 11 + lean, y + 10,  4,  3, COL_BLACK);
    fb_rect(x + 21 + lean, y + 10,  4,  3, COL_BLACK);
    /* Body (jacket) */
    fb_rect(x + 4  + lean/2, y + 18, 28, 16, body);
    /* Tie */
    fb_rect(x + 16 + lean/2, y + 19,  4, 14, COL_GOLD);
    /* Arms */
    fb_rect(x +     lean/2,  y + 18,  5, 14, dark);
    fb_rect(x + 31 + lean/2, y + 18,  5, 14, dark);
    /* Legs — animated walk cycle */
    if (walk_frame == 0) {
        fb_rect(x + 6,  y + 34, 10, 18, dark);  /* left leg forward */
        fb_rect(x + 20, y + 36, 10, 16, dark);  /* right leg back */
    } else {
        fb_rect(x + 6,  y + 36, 10, 16, dark);  /* left leg back */
        fb_rect(x + 20, y + 34, 10, 18, dark);  /* right leg forward */
    }
}

static void draw_player_fallen(int x, int y, int player_idx) {
    uint16_t body = player_idx == 0 ? COL_P1_BODY : COL_P2_BODY;
    uint16_t dark = player_idx == 0 ? COL_P1_DARK : COL_P2_DARK;
    uint16_t hair = player_idx == 0 ? COL_HAIR1   : COL_HAIR2;
    /* Drawn horizontally — head to the left */
    fb_rect(x,      y + 16, 18, 18, COL_SKIN);  /* head on its side */
    fb_rect(x,      y + 16,  7, 18, hair);       /* hair */
    fb_rect(x + 18, y + 20, 32, 12, body);       /* body */
    fb_rect(x + 50, y + 22, 18,  8, dark);       /* legs */
    /* Stars above head */
    fb_rect(x + 2,  y + 4,  6, 6, COL_YELLOW);
    fb_rect(x + 12, y + 1,  6, 6, COL_YELLOW);
    fb_rect(x + 22, y + 5,  6, 6, COL_YELLOW);
}

static void draw_player(const Player *p, int idx) {
    uint16_t label_col = idx == 0 ? COL_P1_BODY : COL_P2_BODY;
    char label[3] = {'P', '1' + idx, '\0'};

    if (p->fallen) {
        draw_player_fallen(p->x, p->y, idx);
    } else {
        bool is_drunk = p->drunk > 0.6f;
        draw_player_upright(p->x, p->y, idx,
                            p->walk_frame, p->drunk_wave, is_drunk);
        /* Name label above player — stays inside game area */
        int label_y = p->y - 14;
        if (label_y >= GAME_Y0)
            fb_text(p->x + PLAYER_W/2 - 9, label_y, label, label_col, 1);
    }
}

/*
 * draw_player_dance — scoring player victory animation.
 * Bounces vertically, alternates arm raise, faster leg cycle.
 * timer counts DOWN from CELEBRATE_DURATION so movement is smooth at start.
 */
static void draw_player_dance(const Player *p, int idx, int timer) {
    uint16_t body = idx == 0 ? COL_P1_BODY : COL_P2_BODY;
    uint16_t dark = idx == 0 ? COL_P1_DARK : COL_P2_DARK;
    uint16_t hair = idx == 0 ? COL_HAIR1   : COL_HAIR2;

    int bx = p->x;
    int by = p->y + (int)(sinf((float)(CELEBRATE_DURATION - timer) * 0.28f) * 10.0f);
    if (by < GAME_Y0) by = GAME_Y0;
    if (by + PLAYER_H > GAME_Y1) by = GAME_Y1 - PLAYER_H;

    fb_rect(bx, by, PLAYER_W, PLAYER_H, body);   /* solid background */

    /* Head + smile */
    fb_rect(bx + 9, by,      18, 18, COL_SKIN);
    fb_rect(bx + 9, by,      18,  6, hair);
    fb_rect(bx +11, by + 12, 14,  3, COL_BLACK); /* smile */
    fb_rect(bx +11, by + 10,  3,  4, COL_BLACK);
    fb_rect(bx +22, by + 10,  3,  4, COL_BLACK);

    /* Arms — alternate raised/diagonal */
    int arm_up = ((CELEBRATE_DURATION - timer) / 6) & 1;
    int ay = arm_up ? by + 4 : by + 10;
    fb_rect(bx - 2, ay,      5, 14, dark);
    fb_rect(bx + 33, ay,     5, 14, dark);

    /* Body + tie */
    fb_rect(bx + 4, by + 18, 28, 16, body);
    fb_rect(bx +16, by + 19,  4, 14, COL_GOLD);

    /* Legs — fast dance cycle */
    int leg = ((CELEBRATE_DURATION - timer) / 4) & 1;
    if (leg) {
        fb_rect(bx + 6,  by + 34, 10, 18, dark);
        fb_rect(bx + 20, by + 36, 10, 16, dark);
    } else {
        fb_rect(bx + 6,  by + 36, 10, 16, dark);
        fb_rect(bx + 20, by + 34, 10, 18, dark);
    }

    /* Exclamation mark above */
    fb_rect(bx + PLAYER_W/2 - 2, by - 22, 4, 12, COL_YELLOW);
    fb_rect(bx + PLAYER_W/2 - 2, by -  7, 4,  5, COL_YELLOW);
}

static void draw_celebration_overlay(int scorer) {
    char buf[48];
    snprintf(buf, sizeof(buf), "PLAYER %d SCORES!", scorer + 1);
    if (game_mode == MODE_1P && scorer == 1)
        snprintf(buf, sizeof(buf), "CPU SCORES!");
    uint16_t col = (scorer == 0) ? COL_P1_BODY : COL_P2_BODY;
    int bw = 500, bh = 54;
    int bx = FB_W/2 - bw/2, by = FB_H/2 - 100;
    fb_rect(bx, by, bw, bh, COL_HUD_BG);
    fb_rect_outline(bx - 1, by - 1, bw + 2, bh + 2, COL_GOLD);
    fb_text(FB_W/2 - text_width(buf, 2)/2, by + (bh - 16)/2, buf, col, 2);
}

/* ── 11. Drink / projectile rendering ────────────────────────────────────── */

static void draw_drink(const Drink *d) {
    if (!d->active) return;
    /* Glass body */
    fb_rect(d->x,     d->y + 3,  DRINK_W,     DRINK_H - 3, COL_DRINK_A);
    fb_rect(d->x + 2, d->y + 5,  DRINK_W - 4, DRINK_H - 7, COL_DRINK_B);
    /* Rim */
    fb_rect(d->x,     d->y,      DRINK_W,     4,            COL_WHITE);
    /* Liquid surface highlight */
    fb_rect(d->x + 3, d->y + 6,  DRINK_W - 6, 3,            COL_WHITE);
}

/* ── 12. HUD rendering ────────────────────────────────────────────────────── */

/*
 * draw_drunk_bar — a colored bar showing drunk level.
 * Color transitions: green → orange → red as level increases.
 */
static void draw_drunk_bar(int x, int y, int bar_w, float drunk) {
    int filled = (int)(drunk * bar_w);
    uint16_t col;
    if      (drunk < 0.5f) col = COL_DRUNK_G;
    else if (drunk < 0.8f) col = COL_DRUNK_O;
    else                   col = COL_DRUNK_R;

    fb_rect(x, y, bar_w, 10, COL_DARKGRAY);       /* background */
    if (filled > 0)
        fb_rect(x, y, filled, 10, col);            /* fill */
    fb_rect_outline(x - 1, y - 1, bar_w + 2, 12, COL_GRAY); /* border */
}

static void draw_hud(void) {
    char buf[32];

    /* HUD background bar */
    fb_rect(0, 0, FB_W, GAME_Y0, COL_HUD_BG);
    fb_rect(0, GAME_Y0 - 2, FB_W, 2, COL_GOLD);

    /* ── Player 1 (left side) ── */
    fb_text(10, 8, "P1", COL_P1_BODY, 2);
    snprintf(buf, sizeof(buf), "SCORE:%d", players[0].score);
    fb_text(50, 8, buf, COL_WHITE, 1);
    fb_text(10, 36, "DRUNK:", COL_GRAY, 1);
    draw_drunk_bar(70, 34, 180, players[0].drunk);
    if (players[0].fallen) {
        fb_text(255, 34, "SMASHED!", COL_DRUNK_R, 1);
    }

    /* ── Player 2 (right side) — fixed positions within TV safe zone ── */
    if (game_mode == MODE_1P)
        fb_text(1130, 8, "CPU", COL_GRAY, 2);
    else
        fb_text(1130, 8, "P2",  COL_P2_BODY, 2);
    snprintf(buf, sizeof(buf), "SCORE:%d", players[1].score);
    fb_text(1130 - 4 - text_width(buf, 1), 8, buf, COL_WHITE, 1);
    fb_text(820, 36, "DRUNK:", COL_GRAY, 1);
    draw_drunk_bar(876, 34, 180, players[1].drunk);
    if (players[1].fallen) {
        fb_text(1060, 34, "SMASHED!", COL_DRUNK_R, 1);
    }

    /* ── Center: win score and proximity indicator ── */
    snprintf(buf, sizeof(buf), "FIRST TO %d", WIN_SCORE);
    fb_text(FB_W/2 - text_width(buf, 1)/2, 5, buf, COL_GOLD, 1);

    /* Proximity indicator */
    int dx = players[0].x - players[1].x;
    int dy = players[0].y - players[1].y;
    int dist = (int)sqrtf((float)(dx*dx + dy*dy));
    bool in_range = dist <= PROXIMITY_RANGE;
    const char *prox_str = in_range ? "IN RANGE" : "TOO FAR";
    uint16_t prox_col    = in_range ? COL_GREEN  : COL_GRAY;
    fb_text(FB_W/2 - text_width(prox_str, 1)/2, 22, prox_str, prox_col, 1);
}

/* ── 13. Title screen icons ───────────────────────────────────────────────── */

/*
 * draw_beer_mug — pixel-art beer mug, ~50×68 px.
 * Drawn entirely with fb_rect; no sprites or image data needed.
 * x, y = top-left corner of bounding box.
 */
static void draw_beer_mug(int x, int y) {
    uint16_t foam    = COL_WHITE;
    uint16_t amber   = C(200, 140, 30);   /* beer body */
    uint16_t glass_c = C(195, 185, 175);  /* glass walls */
    uint16_t wood    = C(110, 70, 20);    /* base */

    /* Foam bubbles — irregular tops */
    fb_rect(x + 6,  y,     10, 5, foam);
    fb_rect(x + 20, y,     11, 6, foam);  /* tallest bubble */
    fb_rect(x + 34, y + 1, 10, 4, foam);
    /* Foam body */
    fb_rect(x + 3,  y + 4,  44, 8, foam);
    fb_rect(x + 1,  y + 7,  48, 6, foam);  /* overflow */

    /* Glass walls */
    fb_rect(x + 2,  y + 12,  4, 46, glass_c);  /* left */
    fb_rect(x + 44, y + 12,  4, 46, glass_c);  /* right */
    fb_rect(x + 2,  y + 58, 46,  4, glass_c);  /* bottom */

    /* Beer fill (amber) */
    fb_rect(x + 6,  y + 13, 38, 44, amber);

    /* Handle — right side */
    fb_rect(x + 48, y + 22, 10, 24, glass_c);     /* outer arc */
    fb_rect(x + 50, y + 27,  6, 14, C(160,150,140)); /* cutout */

    /* Base */
    fb_rect(x,      y + 62, 50,  6, wood);
}

/*
 * draw_cocktail_glass — pixel-art martini / cocktail glass, ~50×72 px.
 * Bowl is a triangle approximated with 7 horizontal strips.
 */
static void draw_cocktail_glass(int x, int y) {
    uint16_t drink  = C(210, 20, 120);   /* magenta cocktail */
    uint16_t glass_c = C(200, 225, 255); /* light blue glass */
    uint16_t cherry = C(220, 30,  30);   /* garnish */
    uint16_t leaf   = C(20,  180, 60);   /* stem leaf */

    /* Bowl — 7 strips, each 7 px tall, narrowing toward the base */
    static const int widths[7] = {50, 44, 38, 32, 26, 20, 14};
    for (int i = 0; i < 7; i++) {
        int w  = widths[i];
        int rx = x + (50 - w) / 2;
        int ry = y + 2 + i * 7;
        fb_rect(rx,     ry, w, 6, drink);    /* drink fill */
        fb_rect(rx - 2, ry, 2, 6, glass_c); /* left glass edge */
        fb_rect(rx + w, ry, 2, 6, glass_c); /* right glass edge */
    }
    /* Rim line across the top */
    fb_rect(x, y + 1, 54, 2, glass_c);

    /* Stem */
    fb_rect(x + 22, y + 51, 6, 14, glass_c);

    /* Base */
    fb_rect(x + 11, y + 65, 32,  5, glass_c);

    /* Cherry garnish on the rim */
    fb_circle(x + 5, y + 6, 5, cherry);
    fb_circle(x + 5, y + 6, 2, C(170, 10, 10));

    /* Tiny leaf next to cherry */
    fb_rect(x + 10, y + 3, 6, 4, leaf);
}

/* ── 14. Title screen ─────────────────────────────────────────────────────── */

static void draw_title(int blink) {
    fb_rect(0, 0, FB_W, FB_H, COL_BLACK);

    /* Decorative casino border — 50px inset from every edge */
    for (int i = 0; i < 20; i++) {
        int gx = i * 64 + 32;
        fb_circle(gx, 50,         8, COL_GOLD);
        fb_circle(gx, FB_H - 50,  8, COL_GOLD);
    }
    for (int i = 0; i < 11; i++) {
        int gy = i * 64 + 60;
        fb_circle(50,          gy, 8, COL_GOLD);
        fb_circle(FB_W - 50,   gy, 8, COL_GOLD);
    }

    /* Title text — centred in y=250–380 (safe zone) */
    const char *line1 = "HERO";
    const char *line2 = "SMASH";
    int s = 4;
    fb_text(FB_W/2 - text_width(line1, s)/2, 250, line1, COL_ORANGE, s);
    fb_text(FB_W/2 - text_width(line2, s)/2, 322, line2, COL_PURPLE, s);

    /* Beer mug — left of title, vertically centred on title block */
    draw_beer_mug(165, 268);
    /* Cocktail glass — right of title */
    draw_cocktail_glass(960, 265);

    /* Subtitle */
    fb_text(FB_W/2 - text_width("A CASINO BRAWLER", 2)/2, 406,
            "A CASINO BRAWLER", COL_GRAY, 2);

    /* Controls — controller buttons */
    fb_text(FB_W/2 - text_width("P1: DPAD + A TO THROW", 1)/2, 450,
            "P1: DPAD + A TO THROW", COL_P1_BODY, 1);
    fb_text(FB_W/2 - text_width("P2: DPAD + A TO THROW", 1)/2, 468,
            "P2: DPAD + A TO THROW", COL_P2_BODY, 1);
    fb_text(FB_W/2 - text_width("GET CLOSE TO THROW - GET THEM SMASHED!", 1)/2, 492,
            "GET CLOSE TO THROW - GET THEM SMASHED!", COL_WHITE, 1);

    /* Keyboard hint for display-container testing */
    fb_text(FB_W/2 - text_width("KEYBOARD: ARROWS=MOVE  X OR Z=THROW", 1)/2, 512,
            "KEYBOARD: ARROWS=MOVE  X OR Z=THROW", COL_DARKGRAY, 1);

    if (blink < 30) {
        fb_text(FB_W/2 - text_width("PRESS A TO START", 2)/2, 540,
                "PRESS A TO START", COL_YELLOW, 2);
    }

    /* Version / credit — below the fold but visible in fullscreen */
    fb_text(FB_W/2 - text_width("AGSP HOMEBREW - 1280X720", 1)/2, 660,
            "AGSP HOMEBREW - 1280X720", COL_DARKGRAY, 1);
}

/* ── 14. Win screen ───────────────────────────────────────────────────────── */

static void draw_win_screen(int w, int blink) {
    fb_rect(0, 0, FB_W, FB_H, COL_BLACK);

    for (int i = 0; i < 20; i++) {
        int gx = i * 64 + 32;
        uint16_t gc = (i & 1) ? COL_GOLD : COL_YELLOW;
        fb_circle(gx, 20,       10, gc);
        fb_circle(gx, FB_H-20,  10, gc);
    }

    uint16_t wcol = (w == 0) ? COL_P1_BODY : COL_P2_BODY;
    char wbuf[32];
    snprintf(wbuf, sizeof(wbuf), "PLAYER %d", w + 1);
    fb_text(FB_W/2 - text_width(wbuf, 4)/2, 200, wbuf, wcol, 4);
    fb_text(FB_W/2 - text_width("WINS!", 4)/2, 300, "WINS!", COL_GOLD, 4);

    snprintf(wbuf, sizeof(wbuf), "SCORE %d - %d",
             players[0].score, players[1].score);
    fb_text(FB_W/2 - text_width(wbuf, 2)/2, 420, wbuf, COL_WHITE, 2);

    if (blink < 30) {
        fb_text(FB_W/2 - text_width("PRESS A TO PLAY AGAIN", 2)/2, 490,
                "PRESS A TO PLAY AGAIN", COL_YELLOW, 2);
    }
}

/* ── Mode and skill selection screens ────────────────────────────────────── */

static void draw_mode_select(int sel) {
    fb_rect(0, 0, FB_W, FB_H, COL_BLACK);
    for (int i = 0; i < 20; i++) {
        int gx = i * 64 + 32;
        fb_circle(gx, 50, 8, COL_GOLD);
        fb_circle(gx, FB_H - 50, 8, COL_GOLD);
    }

    fb_text(FB_W/2 - text_width("SELECT MODE", 3)/2, 230,
            "SELECT MODE", COL_GOLD, 3);

    static const char *mode_names[2] = {"2 PLAYERS", "1 PLAYER"};
    static const char *mode_descs[2] = {"TWO HUMAN PLAYERS", "VS COMPUTER"};

    for (int i = 0; i < 2; i++) {
        uint16_t col = (i == sel) ? COL_YELLOW : COL_WHITE;
        int y = 370 + i * 90;
        if (i == sel)
            fb_text(FB_W/2 - text_width(mode_names[i], 2)/2 - 32, y, ">", COL_ORANGE, 2);
        fb_text(FB_W/2 - text_width(mode_names[i], 2)/2, y, mode_names[i], col, 2);
        fb_text(FB_W/2 - text_width(mode_descs[i], 1)/2, y + 24, mode_descs[i], COL_GRAY, 1);
    }
    fb_text(FB_W/2 - text_width("UP/DOWN TO SELECT  A TO CONFIRM", 1)/2, 580,
            "UP/DOWN TO SELECT  A TO CONFIRM", COL_DARKGRAY, 1);
}

static void draw_skill_select(int sel) {
    fb_rect(0, 0, FB_W, FB_H, COL_BLACK);
    for (int i = 0; i < 20; i++) {
        int gx = i * 64 + 32;
        fb_circle(gx, 50, 8, COL_GOLD);
        fb_circle(gx, FB_H - 50, 8, COL_GOLD);
    }

    fb_text(FB_W/2 - text_width("SELECT DIFFICULTY", 3)/2, 200,
            "SELECT DIFFICULTY", COL_GOLD, 3);

    static const char *skill_names[3] = {
        "CASUAL SIPPER",
        "COMMUNITY BUILDER",
        "HERO"
    };
    static const char *skill_descs[3] = {
        "NOVICE - SLOW AND EASILY CONFUSED",
        "INTERMEDIATE - KNOWS THE MOVES",
        "EXPERT - DRINKS AND DODGES"
    };

    for (int i = 0; i < 3; i++) {
        uint16_t col      = (i == sel) ? COL_YELLOW  : COL_WHITE;
        uint16_t desc_col = (i == sel) ? COL_ORANGE  : COL_GRAY;
        int y = 310 + i * 100;
        if (i == sel)
            fb_text(FB_W/2 - text_width(skill_names[i], 2)/2 - 32, y, ">", COL_ORANGE, 2);
        fb_text(FB_W/2 - text_width(skill_names[i], 2)/2, y, skill_names[i], col, 2);
        fb_text(FB_W/2 - text_width(skill_descs[i], 1)/2, y + 24, skill_descs[i], desc_col, 1);
    }
    fb_text(FB_W/2 - text_width("UP/DOWN TO SELECT  A TO CONFIRM", 1)/2, 630,
            "UP/DOWN TO SELECT  A TO CONFIRM", COL_DARKGRAY, 1);
}

/* ── 15. Collision helpers ────────────────────────────────────────────────── */

static bool aabb(int ax, int ay, int aw, int ah,
                 int bx, int by, int bw, int bh) {
    return ax < bx+bw && ax+aw > bx &&
           ay < by+bh && ay+ah > by;
}

/* Returns true if the given AABB overlaps any obstacle */
static bool hits_obstacle(int x, int y, int w, int h) {
    for (int i = 0; i < num_obs; i++) {
        if (aabb(x, y, w, h, obs[i].x, obs[i].y, obs[i].w, obs[i].h))
            return true;
    }
    return false;
}

/* ── 16. Game initialization ──────────────────────────────────────────────── */

static void game_init(void) {
    map_init();

    /* Player 1 — left side, well away from edges */
    players[0].x = 220;
    players[0].y = 400;
    players[0].score = 0;
    players[0].drunk = 0.0f;
    players[0].drunk_wave = 0.0f;
    players[0].throw_cd = 0;
    players[0].fallen = false;
    players[0].fall_timer = 0;
    players[0].rng = 0xDEADBEEFu;
    players[0].facing_right = true;
    players[0].walk_frame = 0;
    players[0].walk_timer = 8;

    /* Player 2 — right side, well away from edges */
    players[1].x = 1024;
    players[1].y = 400;
    players[1].score = 0;
    players[1].drunk = 0.0f;
    players[1].drunk_wave = 0.0f;
    players[1].throw_cd = 0;
    players[1].fallen = false;
    players[1].fall_timer = 0;
    players[1].rng = 0xCAFEBABEu;
    players[1].facing_right = false;
    players[1].walk_frame = 0;
    players[1].walk_timer = 8;

    /* Clear drinks */
    for (int p = 0; p < 2; p++)
        for (int d = 0; d < MAX_DRINKS; d++)
            drinks[p][d].active = false;

    ai_think_cd = 0;
    ai_mv_x = 0;
    ai_mv_y = 0;
    gstate = GSTATE_PLAY;
}

static void round_reset(void) {
    /* Reset player positions and drunk levels, keep scores */
    int s0 = players[0].score;
    int s1 = players[1].score;
    game_init();
    players[0].score = s0;
    players[1].score = s1;
}

/* ── 17. Movement, physics, drunk effect ─────────────────────────────────── */

/*
 * apply_drunk_to_input — perturbs player input based on drunk level.
 *
 * DEVELOPER NOTE: Drunk perturbation should use smoothed/bandlimited noise,
 * not raw random(). Raw random applied every frame causes the sprite to
 * jitter 1-2 pixels per frame, which looks like sprite flicker rather than
 * drunken stumbling. The LCG here is fast but not smooth — the stumble is
 * intentionally jerky for game-feel, applied only to movement direction, not
 * position directly. The drunk_wave sinusoid (applied to rendering) provides
 * the smooth visual lean without any flicker.
 *
 * At low drunk (< 0.3): no effect.
 * At mid drunk (0.3–0.7): 25% chance each frame the input direction is
 *   rotated ±90° or reversed.
 * At high drunk (> 0.7): 50% chance, plus a 15% chance of a fully random
 *   direction regardless of actual input.
 */
static void apply_drunk_to_input(Player *p, int *dx, int *dy) {
    if (p->drunk < 0.3f) return;

    uint32_t r = lcg_next(&p->rng);
    float threshold = (p->drunk - 0.3f) / 0.7f;   /* 0.0–1.0 */
    uint32_t chance = (uint32_t)(threshold * 180.0f);

    if ((r & 0xFFu) < chance) {
        int flip = (int)((r >> 8) & 3u);
        switch (flip) {
            case 0: { int t = *dx; *dx = *dy;  *dy =  t; } break; /* rotate 90 */
            case 1: *dx = -*dx;                              break; /* flip h */
            case 2: *dy = -*dy;                              break; /* flip v */
            case 3:
                /* High drunk: totally random direction */
                if (p->drunk > 0.7f) {
                    *dx = ((int)((r>>16)&1u))*2 - 1;
                    *dy = ((int)((r>>18)&1u))*2 - 1;
                }
                break;
        }
    }
}

static void move_player(Player *p, int dx, int dy) {
    int speed = PLAYER_SPEED;
    if (p->drunk > 0.6f) speed = PLAYER_SPEED_DRUNK;
    if (p->drunk > 0.9f) speed = 1;

    /* Try X axis */
    int nx = p->x + dx * speed;
    int clamped_nx = nx;
    if (clamped_nx < GAME_X0) clamped_nx = GAME_X0;
    if (clamped_nx + PLAYER_W > GAME_X1) clamped_nx = GAME_X1 - PLAYER_W;
    if (!hits_obstacle(clamped_nx, p->y, PLAYER_W, PLAYER_H))
        p->x = clamped_nx;

    /* Try Y axis */
    int ny = p->y + dy * speed;
    int clamped_ny = ny;
    if (clamped_ny < GAME_Y0) clamped_ny = GAME_Y0;
    if (clamped_ny + PLAYER_H > GAME_Y1) clamped_ny = GAME_Y1 - PLAYER_H;
    if (!hits_obstacle(p->x, clamped_ny, PLAYER_W, PLAYER_H))
        p->y = clamped_ny;

    /* Animate walk cycle */
    if ((dx != 0 || dy != 0) && !p->fallen) {
        if (--p->walk_timer <= 0) {
            p->walk_frame ^= 1;
            p->walk_timer = 8;
        }
        if (dx > 0) p->facing_right = true;
        if (dx < 0) p->facing_right = false;
    }
}

/*
 * try_throw — attempt to throw a drink from player p toward the other player.
 * Checks proximity and cooldown. Returns true if a drink was launched.
 * Shared by human input and AI.
 */
static bool try_throw(int p) {
    Player *pl  = &players[p];
    int other   = 1 - p;
    if (pl->throw_cd > 0 || pl->fallen) return false;
    int ddx  = pl->x - players[other].x;
    int ddy  = pl->y - players[other].y;
    if (ddx*ddx + ddy*ddy > PROXIMITY_RANGE * PROXIMITY_RANGE) return false;
    for (int d = 0; d < MAX_DRINKS; d++) {
        if (!drinks[p][d].active) {
            drinks[p][d].active = true;
            drinks[p][d].owner  = p;
            drinks[p][d].x = pl->x + PLAYER_W/2;
            drinks[p][d].y = pl->y + PLAYER_H/2;
            float fdx = (float)(players[other].x - pl->x);
            float fdy = (float)(players[other].y - pl->y);
            float len = sqrtf(fdx*fdx + fdy*fdy);
            if (len > 0.0f) {
                drinks[p][d].vx = (int)((fdx / len) * THROW_SPEED);
                drinks[p][d].vy = (int)((fdy / len) * THROW_SPEED);
            } else {
                drinks[p][d].vx = pl->facing_right ? THROW_SPEED : -THROW_SPEED;
                drinks[p][d].vy = 0;
            }
            pl->throw_cd = THROW_COOLDOWN;
            cur_sound = (Sound){SND_THROW, 0, 10};
            return true;
        }
    }
    return false;
}

/* ── 18. Input processing ─────────────────────────────────────────────────── */

static void process_input(void) {
    input_poll_cb();

    for (int p = 0; p < 2; p++) {
        /* In single-player mode the AI drives P2 — skip human input for it */
        if (p == 1 && game_mode == MODE_1P) continue;

        Player *pl = &players[p];
        if (pl->fallen) continue;

        int dx = 0, dy = 0;
        if (input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_RIGHT)) dx++;
        if (input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_LEFT))  dx--;
        if (input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_DOWN))  dy++;
        if (input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_UP))    dy--;

        apply_drunk_to_input(pl, &dx, &dy);
        if (dx || dy) move_player(pl, dx, dy);

        /* Throw on button A or B */
        if (input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A) ||
            input_cb(p, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_B))
            try_throw(p);

        if (pl->throw_cd > 0) pl->throw_cd--;
        pl->drunk_wave += 0.12f;
        if (pl->drunk_wave > 6.28318f) pl->drunk_wave -= 6.28318f;
        pl->drunk -= DRUNK_DECAY;
        if (pl->drunk < 0.0f) pl->drunk = 0.0f;
    }
}

/* ── AI: computer player (P2 in 1P mode) ────────────────────────────────── */

/*
 * ai_update — drives P2 when game_mode == MODE_1P.
 *
 * Difficulty tiers:
 *   SKILL_UGL  (Casual Sipper) — slow reactions, often wanders, rarely throws
 *   SKILL_CB   (Community Builder) — medium reactions, balanced chase/throw
 *   SKILL_HERO (Hero)              — fast reactions, aggressive throws, backs away
 *
 * The AI re-evaluates direction every think_rate frames. Between evaluations
 * it continues in the same direction — this produces natural "commitment" to
 * a move rather than instant direction reversal. Drunk perturbation applies
 * to the AI just like a human: apply_drunk_to_input() is called on its move.
 */
static void ai_update(void) {
    if (game_mode != MODE_1P) return;

    Player *ai  = &players[1];
    Player *opp = &players[0];

    /* Advance AI cooldowns and sober-up — these are normally handled inside
     * process_input() for human players but skipped for P2 in 1P mode.     */
    if (ai->throw_cd > 0) ai->throw_cd--;
    ai->drunk_wave += 0.12f;
    if (ai->drunk_wave > 6.28318f) ai->drunk_wave -= 6.28318f;
    ai->drunk -= DRUNK_DECAY;
    if (ai->drunk < 0.0f) ai->drunk = 0.0f;

    if (ai->fallen) return;

    int think_rate, throw_prob, wander_prob;
    switch (skill_level) {
        case SKILL_UGL:
            think_rate = 14; throw_prob =  55; wander_prob = 100; break;
        case SKILL_CB:
            think_rate =  7; throw_prob = 140; wander_prob =  50; break;
        default: /* SKILL_HERO */
            think_rate =  2; throw_prob = 210; wander_prob =  15; break;
    }

    if (ai_think_cd > 0) {
        ai_think_cd--;
        apply_drunk_to_input(ai, &ai_mv_x, &ai_mv_y);
        move_player(ai, ai_mv_x, ai_mv_y);
        return;
    }
    ai_think_cd = think_rate;

    int ddx  = opp->x - ai->x;
    int ddy  = opp->y - ai->y;
    int dist = (int)sqrtf((float)(ddx*ddx + ddy*ddy));
    uint32_t r = lcg_next(&ai->rng);

    if ((r & 0xFFu) < (uint32_t)wander_prob) {
        /* Random wander */
        ai_mv_x = ((int)((r >>  8) & 1u)) * 2 - 1;
        ai_mv_y = ((int)((r >> 10) & 1u)) * 2 - 1;
    } else if (dist <= PROXIMITY_RANGE) {
        /* In throwing range: throw based on probability, then back off */
        if ((int)((r >> 8) & 0xFFu) < throw_prob)
            try_throw(1);
        ai_mv_x = (ddx > 0) ? -1 : 1;
        ai_mv_y = (ddy > 0) ? -1 : 1;
    } else {
        /* Chase the opponent */
        ai_mv_x = (ddx > 0) ? 1 : (ddx < 0 ? -1 : 0);
        ai_mv_y = (ddy > 0) ? 1 : (ddy < 0 ? -1 : 0);
    }

    apply_drunk_to_input(ai, &ai_mv_x, &ai_mv_y);
    move_player(ai, ai_mv_x, ai_mv_y);
}

/* ── 19. Physics update ───────────────────────────────────────────────────── */

static void update_drinks(void) {
    for (int p = 0; p < 2; p++) {
        int target = 1 - p;
        for (int d = 0; d < MAX_DRINKS; d++) {
            Drink *dr = &drinks[p][d];
            if (!dr->active) continue;

            dr->x += dr->vx;
            dr->y += dr->vy;

            /* Out of play area → deactivate */
            if (dr->x < 0 || dr->x >= FB_W || dr->y < GAME_Y0 || dr->y >= FB_H) {
                dr->active = false;
                continue;
            }

            /* Hit obstacle → splash */
            if (hits_obstacle(dr->x, dr->y, DRINK_W, DRINK_H)) {
                dr->active = false;
                continue;
            }

            /* Hit the target player? */
            Player *tgt = &players[target];
            if (!tgt->fallen &&
                aabb(dr->x, dr->y, DRINK_W, DRINK_H,
                     tgt->x, tgt->y, PLAYER_W, PLAYER_H)) {
                dr->active = false;
                tgt->drunk += HIT_DRUNK_GAIN;
                if (tgt->drunk > 1.0f) tgt->drunk = 1.0f;
                cur_sound = (Sound){SND_HIT, 0, 20};

                /* Smash threshold — go to celebration; win check is at celebration end */
                if (tgt->drunk >= 1.0f) {
                    tgt->fallen        = true;
                    tgt->fall_timer    = CELEBRATE_DURATION + 30;
                    players[p].score++;
                    celebrate_player   = p;
                    celebrate_timer    = CELEBRATE_DURATION;
                    cur_sound          = (Sound){SND_SCORE, 0, 40};
                    gstate             = GSTATE_CELEBRATE;
                }
            }
        }
    }

    /* Handle fallen timers */
    for (int p = 0; p < 2; p++) {
        Player *pl = &players[p];
        if (pl->fallen) {
            if (--pl->fall_timer <= 0) {
                pl->fallen = false;
                pl->drunk  = 0.0f;  /* standing up sobers you */
                /* Respawn clear of obstacles */
                pl->x = (p == 0) ? 220 : 1024;
                pl->y = 400;
            }
        }
    }
}

/* ── 20. Audio synthesis ─────────────────────────────────────────────────── */

/*
 * Audio output: PCM 16-bit stereo at 44100 Hz. We generate SPF (735) sample
 * pairs per retro_run() call. The AGSP uses SDL2's ALSA backend for audio;
 * the display container uses SDL_AUDIODRIVER=dummy which still needs valid
 * sample data (silence is fine — just fill with zeros).
 *
 * This synthesiser generates a triangle wave at the current sound's frequency.
 * Triangle waves have no DC offset and produce no clicks at start/end.
 */
static void generate_audio(int16_t *buf, int samples) {
    float freq = 0.0f;
    float amp  = 0.0f;

    if (cur_sound.type != SND_NONE && cur_sound.age < cur_sound.duration) {
        float progress = (float)cur_sound.age / (float)cur_sound.duration;
        switch (cur_sound.type) {
            case SND_THROW: freq = 300.0f; amp = 0.15f * (1.0f - progress); break;
            case SND_HIT:   freq = 200.0f - progress * 100.0f; amp = 0.25f * (1.0f - progress); break;
            case SND_SCORE: freq = 440.0f + progress * 440.0f; amp = 0.3f  * (1.0f - progress); break;
            case SND_WIN:   freq = 440.0f + progress * 220.0f; amp = 0.35f * (1.0f - progress); break;
            default: break;
        }
        cur_sound.age++;
    }

    float phase_inc = freq / (float)AUDIO_HZ;

    for (int i = 0; i < samples; i++) {
        int16_t s = 0;
        if (freq > 0.0f) {
            float t = audio_phase - (float)(int)audio_phase; /* fractional part */
            float v = (t < 0.5f) ? (4.0f*t - 1.0f) : (3.0f - 4.0f*t);
            s = (int16_t)(v * amp * 32000.0f);
            audio_phase += phase_inc;
        }
        buf[i*2]   = s;
        buf[i*2+1] = s;
    }
    if (audio_phase > 1.0e6f) audio_phase -= 1.0e6f; /* prevent float drift */
}

/* ── 21. Main render call ─────────────────────────────────────────────────── */

static void render_frame(void) {
    switch (gstate) {
        case GSTATE_TITLE:
            draw_title(blink_timer);
            break;
        case GSTATE_MODE_SELECT:
            draw_mode_select(menu_sel);
            break;
        case GSTATE_SKILL_SELECT:
            draw_skill_select(menu_sel);
            break;
        case GSTATE_PLAY:
            draw_map();
            for (int p = 0; p < 2; p++)
                for (int d = 0; d < MAX_DRINKS; d++)
                    draw_drink(&drinks[p][d]);
            for (int p = 0; p < 2; p++)
                draw_player(&players[p], p);
            draw_hud();
            break;
        case GSTATE_CELEBRATE:
            draw_map();
            for (int p = 0; p < 2; p++)
                for (int d = 0; d < MAX_DRINKS; d++)
                    draw_drink(&drinks[p][d]);
            /* Fallen player stays fallen; scorer dances */
            draw_player(&players[1 - celebrate_player], 1 - celebrate_player);
            draw_player_dance(&players[celebrate_player], celebrate_player, celebrate_timer);
            draw_hud();
            draw_celebration_overlay(celebrate_player);
            break;
        case GSTATE_WIN:
            draw_win_screen(winner, blink_timer);
            break;
    }
}

/* ── 22. LibRetro API ────────────────────────────────────────────────────── */

void retro_set_environment(retro_environment_t cb) {
    environ_cb = cb;
    /* Tell RetroArch this core doesn't need a game file */
    bool no_game = true;
    cb(RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME, &no_game);
}

void retro_set_video_refresh(retro_video_refresh_t cb)       { video_cb      = cb; }
void retro_set_audio_sample(retro_audio_sample_t cb)         { (void)cb; }
void retro_set_audio_sample_batch(retro_audio_sample_batch_t cb) { audio_batch_cb = cb; }
void retro_set_input_poll(retro_input_poll_t cb)             { input_poll_cb  = cb; }
void retro_set_input_state(retro_input_state_t cb)           { input_cb       = cb; }

void retro_init(void) {
    struct retro_log_callback logging;
    if (environ_cb(RETRO_ENVIRONMENT_GET_LOG_INTERFACE, &logging))
        log_cb = logging.log;
    memset(fb, 0, sizeof(fb));
    gstate      = GSTATE_TITLE;
    blink_timer = 0;
    win_timer   = 0;
    audio_phase = 0.0f;
    cur_sound   = (Sound){SND_NONE, 0, 0};
    map_init();
}

void retro_deinit(void) {}

unsigned retro_api_version(void) { return RETRO_API_VERSION; }

void retro_get_system_info(struct retro_system_info *info) {
    info->library_name     = "Hero Smash";
    info->library_version  = "1.0.0";
    info->valid_extensions = "";
    info->need_fullpath    = false;
    info->block_extract    = false;
}

void retro_get_system_av_info(struct retro_system_av_info *info) {
    info->geometry.base_width   = FB_W;
    info->geometry.base_height  = FB_H;
    info->geometry.max_width    = FB_W;
    info->geometry.max_height   = FB_H;
    info->geometry.aspect_ratio = (float)FB_W / (float)FB_H; /* ~1.778 (16:9) */
    info->timing.fps            = TARGET_FPS;
    info->timing.sample_rate    = AUDIO_HZ;
}

bool retro_load_game(const struct retro_game_info *info) {
    (void)info;

    /*
     * DEVELOPER NOTE — pixel format selection:
     * RGB565 (16-bit) uses half the memory bandwidth of XRGB8888 (32-bit).
     * At 1280×720×60fps that is ~105 MB/s vs ~211 MB/s just for framebuffer
     * writes. On the A7's shared bus to 256 MB DDR3 this is significant.
     * Prefer RGB565 for all AGSP games unless you need 24-bit color accuracy.
     *
     * INIT SEQUENCE BUG TO AVOID:
     * RetroArch calls retro_init() then retro_load_game(). retro_init() already
     * set gstate=GSTATE_TITLE. Do NOT call game_init() here — that sets
     * gstate=GSTATE_PLAY and skips the title screen entirely. The pixel format
     * is the only thing that must be declared in retro_load_game(). Everything
     * else is already set up by retro_init().
     */
    enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_RGB565;
    if (!environ_cb(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt)) {
        if (log_cb)
            log_cb(RETRO_LOG_ERROR, "RGB565 not supported\n");
        return false;
    }

    /* Title screen is active from retro_init(). Game starts when player
     * presses a button in the GSTATE_TITLE handler inside retro_run(). */
    return true;
}

/*
 * retro_run — called once per frame by RetroArch at TARGET_FPS.
 *
 * FLICKER RULE: video_cb() must be called exactly once, at the end of this
 * function, after the framebuffer is completely rendered. Calling it earlier
 * or skipping it causes RetroArch to either tear (DRM page-flip mid-scanout)
 * or repeat a stale frame, both of which look like flicker.
 */
void retro_run(void) {
    /* ── State machine ── */
    switch (gstate) {

        case GSTATE_TITLE:
            input_poll_cb();
            if (menu_move_cd > 0) { menu_move_cd--; break; }
            if (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A)     ||
                input_cb(1, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A)     ||
                input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START) ||
                input_cb(1, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START)) {
                gstate       = GSTATE_MODE_SELECT;
                menu_sel     = 0;
                menu_move_cd = 20;
            }
            break;

        case GSTATE_MODE_SELECT: {
            input_poll_cb();
            if (menu_move_cd > 0) { menu_move_cd--; break; }
            bool nav = input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_UP)   ||
                       input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_DOWN);
            if (nav) { menu_sel = 1 - menu_sel; menu_move_cd = MENU_MOVE_CD; }
            if (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A) ||
                input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START)) {
                game_mode = (menu_sel == 1) ? MODE_1P : MODE_2P;
                if (game_mode == MODE_1P) {
                    gstate       = GSTATE_SKILL_SELECT;
                    menu_sel     = 0;
                    menu_move_cd = 20;
                } else {
                    game_init();
                }
            }
            break;
        }

        case GSTATE_SKILL_SELECT: {
            input_poll_cb();
            if (menu_move_cd > 0) { menu_move_cd--; break; }
            if (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_UP) && menu_sel > 0)
                { menu_sel--; menu_move_cd = MENU_MOVE_CD; }
            if (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_DOWN) && menu_sel < 2)
                { menu_sel++; menu_move_cd = MENU_MOVE_CD; }
            if (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A) ||
                input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START)) {
                skill_level = (SkillLevel)menu_sel;
                game_init();
            }
            break;
        }

        case GSTATE_PLAY:
            process_input();
            if (game_mode == MODE_1P) ai_update();
            update_drinks();
            break;

        case GSTATE_CELEBRATE:
            if (--celebrate_timer <= 0) {
                if (players[celebrate_player].score >= WIN_SCORE) {
                    winner    = celebrate_player;
                    win_timer = 0;
                    cur_sound = (Sound){SND_WIN, 0, 180};
                    gstate    = GSTATE_WIN;
                } else {
                    round_reset();  /* resets positions, keeps scores, sets GSTATE_PLAY */
                }
            }
            break;

        case GSTATE_WIN:
            win_timer++;
            input_poll_cb();
            if (win_timer > 90 &&
               (input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A)     ||
                input_cb(1, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A)     ||
                input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START) ||
                input_cb(1, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_START))) {
                players[0].score = 0;
                players[1].score = 0;
                menu_sel     = 0;
                menu_move_cd = 20;
                gstate       = GSTATE_TITLE;
            }
            break;
    }

    blink_timer = (blink_timer + 1) % 60;

    /* ── Render ── */
    render_frame();

    /* ── Video output ── */
    video_cb(fb, FB_W, FB_H, (size_t)FB_PITCH);

    /* ── Audio output ── */
    static int16_t audio_buf[SPF * 2]; /* stereo */
    generate_audio(audio_buf, SPF);
    audio_batch_cb(audio_buf, SPF);
}

/* Required stubs */
void   retro_set_controller_port_device(unsigned port, unsigned device)
                               { (void)port; (void)device; }
bool   retro_load_game_special(unsigned t, const struct retro_game_info *i, size_t n)
                               { (void)t; (void)i; (void)n; return false; }
void   retro_unload_game(void) {}
unsigned retro_get_region(void) { return RETRO_REGION_NTSC; }
void  *retro_get_memory_data(unsigned id) { (void)id; return NULL; }
size_t retro_get_memory_size(unsigned id) { (void)id; return 0; }
size_t retro_serialize_size(void)         { return 0; }
bool   retro_serialize(void *d, size_t s) { (void)d; (void)s; return false; }
bool   retro_unserialize(const void *d, size_t s) { (void)d; (void)s; return false; }
void   retro_cheat_reset(void) {}
void   retro_cheat_set(unsigned i, bool e, const char *c) { (void)i; (void)e; (void)c; }
void   retro_reset(void) { round_reset(); }

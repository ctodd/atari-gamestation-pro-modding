# Documentation Consolidation Proposal

## The problem

`hardware-and-roadmap.md` and `modding-guide.md` are largely parallel — the sub-agent review identified 15 overlapping sections covering the same content. The main structural difference: `hardware-and-roadmap.md` has 71 inline citations from the original research; `modding-guide.md` is an unnumbered reformatting that added networking and kernel modules.

Sections duplicated near-verbatim:
- Hardware specs table (3×)
- Emulator stack / game_type table (3×)
- Firmware versions table (3×)
- Brad's 1.30c description (2×)
- Device comparison table AGSP/THEC64/2600+ (2×)
- GPL/licensing analysis (3×)
- ROM sourcing (2×)
- PCUAE description (3×)
- Mod-approach comparison table (2×)
- Custom game_type routing snippet (3×)
- Flashing procedure / rkdeveloptool commands (5×)
- Recommended steps / checklist (4×)

---

## Proposed approach: Archive + Specialise

**Do not consolidate into a single document.** The two files serve different audiences and purposes; the best outcome is making each document focused rather than trying to merge them.

### Role of each document after consolidation:

| Document | New role | Unique content |
|---|---|---|
| `hardware-and-roadmap.md` | **Research reference** — hardware specs, device comparisons, full citation list | 71 inline citations, AtariAge forum history, full attribution chain, sourcing confidence levels |
| `modding-guide.md` | **Developer reference** — practical how-to, networking, kernel modules | Networking section, kernel module loading, USB gadget, diagnostics checklist, custom firmware pipeline |
| `firmware-custom-build.md` | Firmware build workflow | Injection point, build steps, SQL schema |
| `usb-and-networking.md` | USB / networking specifics | USB port map, kernel module build procedure |
| `firmware-findings.md` | Lab notebook | Raw analysis sessions |

### Changes required in `modding-guide.md`

Replace the following sections with a one-paragraph summary + link to `hardware-and-roadmap.md`:

1. **Hardware specs table** → "Hardware specs and confidence levels: see `hardware-and-roadmap.md § 1`"
2. **Emulator stack table** → "Full emulator stack with citations: see `hardware-and-roadmap.md § 1`"
3. **Firmware versions table** → keep the condensed bullet list; add "Full version history with patch notes: see `hardware-and-roadmap.md § 1`"
4. **Device comparison table** → keep the table (useful for context), remove the "What is shared / What differs" prose paragraphs (they're identical), add link
5. **Brad's 1.30c description** → keep the numbered list of what it does (useful), remove the distribution history / download count / AtariAge history (fully covered with citations in `hardware-and-roadmap.md § 3`)
6. **GPL/licensing analysis** → keep the two-sentence summary + GPL source request recommendation; remove the full analysis (covered with citations in `hardware-and-roadmap.md § 3`)
7. **ROM sourcing** → keep only the defensible sources list; remove the Atari Vault / DMCA / RetroMiniStore detail (covered in `hardware-and-roadmap.md § 6`)
8. **PCUAE description** → keep install steps and the boot hook explanation; remove version history / download sizes / antivirus note (covered in `hardware-and-roadmap.md § 7`)
9. **Mod-approach comparison table** → keep (useful summary), remove following prose
10. **Recommended steps checklist** → remove entirely; superseded by `DEVELOPER.md § 10`

### Changes required in `hardware-and-roadmap.md`

None — it stays as the research document with all citations intact.

Add at the top of Section 2 (Relationship to THEC64…): a link to `modding-guide.md` for the networking and kernel module content that isn't in `hardware-and-roadmap.md`.

### Changes required in other docs

| Document | Change |
|---|---|
| `README.md` | "Hardware reference: `docs/hardware-and-roadmap.md`" in the sources section |
| `DEVELOPER.md` | Replace "see `docs/modding-guide.md`" links with specific section links |
| `docs/firmware-custom-build.md` | Link to `hardware-and-roadmap.md § 1` for emulator stack instead of repeating it |

### Cross-references to add

Add Markdown heading links (e.g. `[hardware specs](../docs/hardware-and-roadmap.md#1-hardware-what-the-agsp-is-built-on)`) where content is summarised and deferred.

---

## Expected outcome

- `hardware-and-roadmap.md`: ~unchanged (preserve all citations)
- `modding-guide.md`: ~40% shorter, fully unique content, links to `hardware-and-roadmap.md` for research depth
- No information is lost
- No link in DEVELOPER.md or README.md breaks

---

## What NOT to do

- Do not merge into one document — the citation density of `hardware-and-roadmap.md` would overwhelm the practical guide sections of `modding-guide.md`
- Do not create a `docs/reference/` subdirectory — adds navigation depth without benefit at this scale
- Do not rewrite the citation footnotes — they're the most valuable part of `hardware-and-roadmap.md`

---

## Decision needed

This is a proposal, not an implementation. Approve the approach and I'll make the edits. The changes to `modding-guide.md` are deletions and link additions — low risk of losing information.

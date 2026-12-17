# Magnitudes and verdicts

Added in 1.3.0. The panel used to grade a temperature and a wattage against numbers we had chosen,
and paint the result coral when they were exceeded. Both numbers were wrong, and the way they were
wrong made the panel cry wolf on a healthy machine.

## What was measured

`Tools/thermalprobe` puts every core and the GPU under sustained load, samples through the shipping
`Sampler`, and records what macOS says about it at the same time. Run on an M4 Max (E4 + P12,
64 GB, two fans), 2026-09-09:

| Machine state | CPU avg | CPU peak | GPU | System power | macOS `thermalState` |
|---|---|---|---|---|---|
| Ordinary desktop use, 20–36 % CPU | 67–82 °C | **76–90 °C** | 64 °C | 33–42 W | `nominal` |
| Video render plus a full-load probe | 96–110 °C | **105–117 °C** | 85–91 °C | 96–**143 W** | `nominal` → **`fair`** |

Against the thresholds that were shipping:

- **CPU/GPU hot at 92 °C.** Every one of 147 load samples graded hot. macOS never once said worse
  than `fair` — never `serious`, never `critical`. And ordinary browsing peaked at 89.5 °C, 2.5 °C
  short of a coral panel.
- **Power hot at the chip envelope, coded as 80 W for a Max.** Measured peak was 142.8 W, so the
  table was low by 78 %. Its warm point of 36 W sat below ordinary use, which is why the PWR
  feather was amber almost all the time. On a base-chip Air the warm point was 9.9 W — less than
  the machine draws with the display on and a browser open.

The envelope table read like package-power figures, but `sysPower` is SMC `PSTR`: the whole
machine, display included. It was measuring something other than what it was calibrated against.

## The principle

Two kinds of signal were being drawn the same way.

A **verdict** comes from the OS or a published limit and means something is wrong:
`ProcessInfo.thermalState`, memory pressure, the battery outside Apple's operating range, the SSD
past its vendor rating.

A **magnitude** is a number graded against a threshold we picked: die temperature, watts.

**Verdicts may reach coral. Magnitudes cap at amber.**

This was already the rule for CPU and GPU *load* — `busy()` in the panel caps them, because a GPU
at 100 % is doing what it was asked to do. 1.3.0 finishes the thought.

The point is not that the new thresholds are better guesses. It is that a mis-calibrated magnitude
can now only be **cosmetically** wrong — amber arrives early or late — instead of raising a false
alarm. Coral that fires on nothing teaches the reader to stop looking, which is the one thing this
palette cannot afford.

## What changed

**`thermalState` is displayed, in words, as the first row of the THERMALS card.** Always present,
so its absence never has to be interpreted. Apple's four levels get their consequence rather than
their name:

| Apple | Shown | Colour |
|---|---|---|
| `nominal` | Nominal · 正常 | none |
| `fair` | Slightly elevated · 略高 | none |
| `serious` | Performance reduced · 性能已受限 | amber |
| `critical` | Cooling down · 正在强制降温 | coral |

`fair` is documented as thermals slightly elevated with fans possibly audible. That is a machine
working, not a machine in trouble, so it takes no colour.

**The die temperature channels take their band from the thermal state.** Temperature still fills
the feather — `tempWarm` 95 °C, `tempFill` 110 °C, calibrated on the measurements above — but caps
at amber. `serious` lifts both die channels to amber, `critical` to coral.

**Power can no longer reach coral at all.** Warm at 85 % of a corrected envelope; the battery
conditions folded into the same channel — outside 38/42 °C, below 20/10 % unplugged — keep their
path to coral, because those are real limits.

**Low Power Mode appears in the verdict line** when it is on. It caps performance deliberately, and
a panel that cannot see it leaves the reader hunting for a fault that is a setting.

**The verdict names one condition once.** When the thermal state is what lifted a channel, that
channel is not listed again beside it — otherwise `serious` read as
*Performance reduced · GPU warm · 72 % to its limit*, where the 72 % was the state's own
contribution and the GPU might be cold.

**The temperature bars span 20–120 °C**, not 20–100. At 117 °C every bar pinned to full, exactly
when the row mattered. And the hover no longer claims a throttle point for the die sensors — they
have no published one. It says who decides instead.

## A magnitude on its threshold holds its band (1.6.0)

A reading that sits on a threshold changes band with every sample. Recorded on 2026-10-09 under a
steady load that held the hottest core at 94–96 °C: the verdict line went from "CPU warm" to "All
five channels calm" and back nine times in forty seconds, and the wing in the menu bar blinked with
it. The band is a statement about the machine, and the machine had not changed.

So a magnitude that has turned warm stays warm until it is clearly below the line again:

| Magnitude | Turns warm at | Lets go below |
|---|---|---|
| CPU average, CPU peak, GPU die | 95 °C | 92 °C |
| System power | 85 % of the chip's envelope | 80 % |

While it is held, the feather stands on the warm mark and the line reads "72 % to its limit",
which is what warm has always meant. Power is the exception since 1.7.2: its line quotes the
watts — "Power warm · 185 W" — because its envelope is a guess per chip class, and an M5 Max
Mac Studio drawing 185 W against a coded 140 was told "86 % to its limit", the drawing's cap. A
battery condition still gives a percentage; that limit is real. Since 1.7.6 the CPU and GPU do the
same with their temperature — "CPU warm · 113°C" — after an M4 Max at 113 °C was told "86 % to
its limit". A feather that macOS's thermal state lifted, rather than the reading, keeps the
percentage. `Snapshot.held` carries the latch from one sample to the next
and is the only state a band has; `channels()`, the menu-bar figure and the THERMALS row all read
it, so they cannot disagree. Holding never lifts anything to coral.

Only magnitudes are held. A verdict — memory pressure, the battery's range, the SSD's rating, the
thermal state itself — is somebody else's line, and is reported exactly where they drew it.

`Tools/thresholds` replays a reading hovering between 90 and 96 °C: ten band changes without the
hold, two with it.

## Memory was a magnitude dressed as a verdict (1.7.0)

This document has always listed memory pressure among the verdicts. It was not one. Until 1.7.0
the app took `kern.memorystatus_level` — free memory as a percentage — and graded it against two
numbers of its own: under 75 was amber, under 45 coral. Over 85 % in use was amber as well.

macOS decides memory pressure differently, and publishes the answer. The kernel compares the
*uncompressed* memory still available with the compressor's thresholds, and checks whether the
compressor itself has room; how much memory is in use does not enter into it
(xnu `osfmk/vm/vm_pageout.c`, `VM_PRESSURE_NORMAL_TO_WARNING` and its three siblings). The result is
`kern.memorystatus_vm_pressure_level`: 1 normal, 2 warning, 4 critical — the green, yellow and red
of Activity Monitor's graph. On macOS it needs no privilege to read.

| Going | Line, as a share of available memory (Mac with more than 3 GB) |
|---|---|
| normal → warning | below 50 % |
| warning → critical | below 34 %, or the compressor is nearly full |
| critical → warning | above 40 % |
| warning → normal | above 60 % |

The up and down lines differ, so the level does not flap, and the app adds no hold of its own.
The divisors behind those percentages depend on the Mac's memory size (`vm_compressor.c`), which is
one more reason not to copy them: the app reads the level and recomputes nothing.

**Measured, 2026-10-12, M4 Max, macOS 27.0.1** (`Tools/compare-rails.sh`, which sets the level by
hand with `memory_pressure -S`):

- Level set to warning for 12 s, then critical for 8 s: the sysctl read 2, then 4, and was back at
  1 within a second of the reset. Free memory stayed at 81–82 % throughout. **The old rule called
  all twenty seconds calm.**
- The other way round: memory in use rose from 61 % to 77 % in twenty seconds (the probe was
  leaking) and the level never left normal.

So the rule is now the system's, whole:

| macOS says | Shown | Colour | MEM feather |
|---|---|---|---|
| normal | Normal · 正常 | none | solid; how full memory is only sets the length of the legend bar |
| warning | Warning · 警告 | amber | on the warm mark |
| critical | Critical · 严重 | coral | full |
| nothing readable | — | none | calm |

Unlike a die temperature, memory gets no amber of our own. A temperature may reach amber on a
threshold we chose because macOS offers nothing between "nominal" and "performance reduced".
For memory it offers all three states, so there is nothing left for a guess to add.

Beside the word is **how long** — "Warning · 12m" — counted from the moment the level left normal
and not restarted when warning becomes critical. A spell already under way when the app starts is
printed as a floor: "12m+". The verdict line says the same thing in place of a percentage:
*Memory pressure warning · 12m*. And while the pressure lasts, the process list is ordered by
memory instead of CPU, because the question has changed from who is busy to who is holding it.
Since 1.7.5 a click on the card's title asks for the other order; the choice holds until the
pressure level next changes, and then the list follows the machine again (`Sampler.processOrder`).

`Tools/thresholds` sweeps every combination of memory in use, free percentage and level —
12,663 of them — and fails if anything but the level moves the band.

<img src="dashboard-pressure-dark.png" alt="The panel with macOS reporting memory pressure: the verdict line, the MEM feather, the memory figure and the Pressure row in amber, and the process list ordered by memory." width="330">

Rendered with `PWEMON_PRESSURE=warning`, which sets the level for one process without touching the
system's. The "+" is that switch showing: the pressure was on before the app started looking.

## Still guesses, and that is now safe

`tempWarm` / `tempFill` and the power envelope table are calibrated on **one machine**. Max is the
measured figure; Base, Pro and Ultra are that correction applied proportionally and are unverified.
On a chip that never reaches 95 °C the die channels simply stay calm, which is true of that machine.

**The iMac is its own row (1.8.1).** The system figure on an iMac carries a 24-inch screen, which
the Base row — scaled from a laptop — never allowed for. In a shop on 2026-11-09 two idle M6 iMacs
read 38 W and 45 W with 0.1 W on the rails and were told "Power warm". An M3 iMac with its screen
nearly dark reads 16 W idle and 30 W rendering in Blender (2026-11-11), so most of the gap is
brightness. The iMac row is 38 W for the chip plus 40 W for the screen, 78 W: idle at any brightness
stays calm, full brightness with the chip at full load turns warm. It is chosen by what the machine
has — a built-in screen and no battery (`Hardware.powerClass`) — because iMac model identifiers
changed from `iMac21,x` to `Mac15,x` and the M6 one is not known here. Unverified until one iMac is
read at full brightness under full load; `pwemon --channels` prints the class it chose.

`Tools/thresholds` holds the line that makes this acceptable: it sweeps 0–200 °C and 0–400 W with
macOS reporting nominal and **fails the build if any magnitude reaches hot**, then checks that all
eight verdicts still do. 114,171 assertions (1.8.1).

## Re-measuring on another chip

```bash
swiftc -O -swift-version 5 Sources/Core/*.swift Tools/thermalprobe/main.swift \
  -o /tmp/thermalprobe -framework IOKit -framework Metal
/tmp/thermalprobe 240 60          # 240 s of load, then 60 s watching it fall
```

It will make the fans loud and the machine hot; that is the point. Read the peak line and the
`samples graded HOT by temperature while macOS said nominal` count at the end. Anything above zero
in that count on a machine doing ordinary work means the magnitude thresholds want another look —
never that the machine wants one.

Note that the probe measures whatever else is running too. The first run of this one was taken on a
Mac that turned out to be rendering video throughout, which is why its cooldown phase never cooled.
Check what else is busy before reading the numbers as a baseline.

## What 1.7.4 to 1.7.6 taught (2026-10-14 to 10-16)

- **Fix the class, not the case in front of you.** 1.7.2 stopped the power line printing "86 % to
  its limit", the drawing's cap. The CPU and GPU lines cap the same way and kept doing it until an
  M4 Max at 113 °C showed it in 1.7.6. When a fix is about a kind of thing — every magnitude that
  caps at warm — list every member before shipping.
- **Check the surface people see.** 1.7.5's clickable title was verified in `--panel-window`, a
  borderless window. The popover gives first focus to the first focusable view, so there it wore
  the system's blue focus ring. Computer use cannot see the popover; Lee's screenshot did.
- **A new control copies the panel's controls.** Every other button already had
  `.focusable(false)` and `.focusEffectDisabled()`. A new one starts from those, not from
  `.buttonStyle(.plain)` alone.

## What 1.8.0 and 1.8.1 taught (2026-10-29 to 11-11)

- **A guess per chip is also a guess per shape.** `PSTR` is the whole machine, so the Base row —
  scaled from a laptop — told every idle iMac it was near its limit; its 24-inch screen was never in
  the number. When a figure covers the whole machine, list the shapes it comes in (laptop, desktop
  with no screen, all-in-one) before choosing one limit for them.
- **Decide by capability, not by model name.** iMac identifiers went `iMac21,x` → `Mac15,x` →
  `Mac16,x`, and the M6 one is not known here. "A built-in screen and no battery" needed no table
  and was right on the first iMac it met (Lee's M3, 2026-11-11).
- **When a screenshot contradicts the shipped code, ask which version is running.** A 37 W
  reading in amber after 1.8.1 shipped came from a 1.8.0 process still in the menu bar. Asking
  first costs one message; diagnosing the wrong build costs a release.
- **Get the sensor list before explaining a temperature.** On the M3 iMac, 101 °C was first called
  Apple's quiet fan policy, then 114 °C at 3 W of CPU looked like a misfiled sensor, and the ranked
  list (README, "If a temperature looks wrong") showed twenty `Tp` keys cooling together — real
  readings. Two turns of the explanation in one afternoon; the list would have settled it in one.
  Ask for it first, and say "inferred" until it arrives.
- **`Tp` is a convention, not a location.** Apple does not publish where its sensors sit. "CPU
  max" is the hottest `Tp`/`Te`/`Ts` key, which on a chip with a busy GPU can read far above what
  the CPU's own power would explain. It is still a real temperature on the die.
- **A shop is a test lab.** Photos of two M6 iMacs in an Apple Store confirmed 1.8.0's three tiers,
  frequencies and fan count, and found the iMac envelope bug, without owning an M6.

## 1.9.1: a hot die says whether it is being slowed (2026-12-17)

"CPU warm · 114°C" answers how hot, and not the question that followed it twice on the M3 iMac:
is that a problem? The answer was already on screen — *Thermal state Nominal* in the THERMALS card —
but nobody connected the two. `notSlowed(thermal:)` puts it on the verdict line's hover and at the
end of what VoiceOver reads, only while a die channel has left calm and the state is below
`serious`. From `serious` on, the line itself leads with *Performance reduced*, so the note would
contradict it. Colour, feathers and bands are unchanged: this is words only. Six assertions in
`Tools/thresholds` hold that it speaks at nominal and fair, stays silent at serious, on a calm Mac,
and for memory pressure alone.

`pwemon --report` gathers what a Mac we have not seen needs in one run (README, "A Mac we have not
seen"). Beyond what the app reads, it lists every SMC temperature family and the raw `PSTR`,
`PDTR`, `PD0R` keys: other monitors report `Tm` as the Performance cores on Super-core chips, and
`PDTR`/`PD0R` where a desktop's `PSTR` is zero. Neither is measured here; one shop visit settles
both. On the M4 Max, 2026-12-17, it showed a `Tf` family of 32 keys whose top five read a steady
96–100 °C while every `Tp` key read 60–90 °C — not a live temperature as far as this Mac shows, and
correctly outside what the app reads. Not verified what `Tf` is.

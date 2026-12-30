<div align="center">

# PWE Monitor

**A menu-bar hardware monitor for Apple Silicon Macs.**
One self-contained app — no Homebrew, no helper processes, no runtime to install.

[![Download](https://img.shields.io/badge/download-latest%20release-0E1729?style=flat-square)](https://github.com/kenshinice-ai/pwemacmonitor/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-14%2B-A16207?style=flat-square)](#requirements)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1–M6-A16207?style=flat-square)](#requirements)
[![License](https://img.shields.io/badge/license-MIT-0E1729?style=flat-square)](LICENSE)

*PWE · 天域出品*

**English** · [简体中文](README.zh-Hans.md)

<img src="docs/menubar-full-dark.png" alt="Menu bar readout" width="285">

<img src="docs/dashboard-dark.png" alt="Dashboard, dark" width="330"> <img src="docs/dashboard-light.png" alt="Dashboard, light" width="330">

<sub>English and 简体中文, following the Mac or set in the app.</sub>

</div>

---

## What it shows

Everything on one page, refreshed every 1–5 seconds.

| Source | Metrics |
|---|---|
| **IOReport** | Per-core frequency and usage for every kind of CPU core — two on M1 to M5, three on M6 · GPU frequency and usage · CPU / GPU / Neural Engine / DRAM power |
| **SMC** | CPU and GPU die temperatures · fan RPM and maximum · whole-system power draw |
| **IOHID** | SSD (NAND) temperature · battery temperature · every PMU die sensor — around 200 in total |
| **Mach / sysctl / IOKit** | Memory (app, wired, compressed, swap and its read/write rate, macOS's own pressure level and how long it has held) · SSD capacity and throughput · network throughput and address · load average · battery percentage, power flow, cycles and health · top processes (by CPU, or by memory while macOS reports pressure — click the card's title for the other order) |

Two of these are worth calling out, because most menu-bar monitors do not have them:

- **Where the chip's watts go.** The stacked rail under the core row splits compute power by rail —
  CPU, GPU, and on macOS 26 and earlier the Neural Engine and DRAM too — read from Apple's own
  counters rather than estimated. macOS 27 updates the CPU, ANE and DRAM energy counters only every
  few minutes; the CPU rail is recovered from the per-cluster power histograms, which still update
  every second, the Neural Engine from the CLPC driver's own counter, and DRAM is left out rather
  than shown as zero. A chip that lists no such histograms — an M3, an M5 Max — gets its CPU rail
  from CLPC as well, once the GPU's two counters have been seen to agree. Each was checked against
  Apple's `powermetrics` on an M4 Max; the M3 and M5 Max route has not been.
  [How, and what the comparison found](docs/power-rails.md).
- **Per-core residency.** Each bar is one physical core, frequency-weighted, grouped by kind of core
  as the system reports them — efficiency and performance up to M4, performance and super on M5,
  all three on M6. Hover a bar for its exact frequency. The load average sits
  under the bars it describes — how many threads are running or waiting for one of those cores.

The network card draws traffic over the same window as the sparklines above it, with the two
figures it is made of underneath. It counts the machine's own links — Ethernet and Wi-Fi — and does
not count the same bytes again through a VPN or a relay.

## The verdict, in one line

The mark states all five channels exactly, and says nothing. Under the wordmark is the sentence
that goes with it — *All five channels calm*, *Memory pressure warning · 6m · +2 more*, or
*Power warm · 185 W* —
which is also what VoiceOver reads when it reaches the mark. It is the only line in the panel
that is coloured while everything else is quiet, because colour here means *look at this*.

When the line says a chip is hot — *CPU warm · 108°C* — and macOS has not started slowing it,
holding the pointer over the line says so: macOS rates the thermal state Nominal, so the chip is
running at full speed. Once macOS does slow it, the line itself leads with *Performance reduced*.

## Language

English and 简体中文. The app follows your Mac by default; **Language** in the settings menu
overrides it, which matters because a great many Chinese speakers run macOS in English on purpose.

Five things stay in English in both: the wordmark, the five channel keys `MEM SSD PWR GPU CPU`,
the power rails `CPU GPU ANE DRAM`, units, and everything `--probe` and `--json` print — that last
one is a machine interface, and translating it would break every script reading it.

## Menu bar

Left-click opens the dashboard. Right-click opens settings.

| | |
|---|---|
| <img src="docs/menubar-icon-dark.png" width="90"> | **Wing only** — the mark itself is the gauge |
| <img src="docs/menubar-compact-dark.png" width="176"> | **Power + temperature** |
| <img src="docs/menubar-full-dark.png" width="237"> | **CPU + power + temperature** |

Each figure keeps the room its longest value needs, so the icons beside it stay where they are when
the watts go from 9.9 to 10.

### It fits the Mac it is on

The cards are decided by what the machine has, once, at launch: a Mac mini, Studio or iMac has no
battery card and no battery row in THERMALS; a MacBook Air has no fans card. Whatever is left is
paired two to a row and a card left over spans the row — so no Mac carries a card that says "none"
for its whole life, and switching a card off in **Panel Sections** reflows the rest rather than
leaving a hole.

| MacBook Pro | Mac mini · Studio · iMac | MacBook Air |
|---|---|---|
| <img src="docs/dashboard-dark.png" width="220"> | <img src="docs/dashboard-desktop-dark.png" width="220"> | <img src="docs/dashboard-fanless-dark.png" width="220"> |

The settings menu also carries **Refresh Every** (1–5 s), **Panel Sections** — every card, and the
~200-key PMU sensor dump, each switchable and remembered — **Launch at Login**, **Language**, **Open Activity Monitor** — seeing which process is
pegging a core is half the job, and this app deliberately cannot kill anything — and **Copy
Diagnostics**, which puts the `--probe` reading plus the version and OS build on the clipboard for
a bug report. **Save a Report…** writes what `pwemon --report` prints to a file, without Terminal.

If a crowded menu bar hides the wing, open the app again: the panel comes up by itself, in a window
of its own when there is no wing to hang it on. On a screen shorter than the panel, the bottom edge
fades and names the cards below it.

### The mark is the gauge

The wing is not decoration sitting next to the readings. Each of its five feathers is one health
channel — memory, storage, power, GPU, CPU, reading outward from the short feather at the bottom.
Colour travels out along a feather as that channel approaches its limit, so the panel's header
tells you *which* subsystem is under load without your reading a single number.

In the menu bar the wing carries one colour, not five: at 22 pt a feather is about a point thick,
and five tints there turn into a smear. Whole-mark colour answers the only question a menu bar can
answer — is anything wrong — and the panel answers the rest. [The full design record, including
the prototype that settled it, is in `docs/wing-states.md`](docs/wing-states.md).
[How the two languages
work, and the three traps that produced bugs, is in `docs/localisation.md`](docs/localisation.md).
[Where the panel's height goes, and the five
layouts costed against it, is in `docs/panel-height.md`](docs/panel-height.md).
[Why a magnitude may not turn the panel red, with the
measurements behind it, is in `docs/thermal-verdict.md`](docs/thermal-verdict.md).
[How the power rails are scaled and coloured, and what
macOS 27 stopped reporting, is in `docs/power-rails.md`](docs/power-rails.md).

When nothing is wrong the mark is drawn solid, exactly as the brand standard draws it.

### What the colours mean

| Colour | State | Triggered by |
|---|---|---|
| *none — normal ink* | Calm | everything inside the normal envelope |
| **Amber** | Warm | macOS has reduced performance for heat · macOS reports memory pressure *warning* · SSD ≥ 55 °C · battery over 38 °C or under 20 % on battery · a die or the power rail near its ceiling |
| **Coral** | Hot | macOS is cooling the machine down · macOS reports memory pressure *critical* · SSD past its 68 °C rating · battery over 42 °C or under 10 % on battery |

Coral is reserved for a **verdict** — something macOS or a published limit says is wrong. A
**magnitude** we grade ourselves, like a die temperature or a wattage, tops out at amber however
high it goes. That is not a stylistic choice: the thresholds this replaced called an M4 Max hot
through 147 consecutive samples of ordinary sustained work while macOS never said worse than
*fair*, and ordinary browsing came within 2.5 °C of a red panel.
[The measurements and the policy are in `docs/thermal-verdict.md`](docs/thermal-verdict.md).

A magnitude that has turned amber stays amber until it is clearly below the line again — 3 °C for
a die — so a core sitting at 95 °C does not make the wing blink.

A calm reading is deliberately not coloured. It renders in the ordinary text ink, so colour in this
interface always means *look at me* — you can tell at a glance from across the room whether anything
needs attention. Every reading is graded on its own value: the hottest core and the core average
carry separate verdicts, because it is the hottest one that throttles.

## Install

### Download

1. Grab the `.dmg` from the [latest release](https://github.com/kenshinice-ai/pwemacmonitor/releases/latest).
2. Drag **PWE Monitor** onto **Applications**.
3. Open it. There is no window — look for the wing in your menu bar.

### Homebrew

```bash
brew install --cask kenshinice-ai/tap/pwe-mac-monitor
```

The cask source lives in [`Casks/pwe-mac-monitor.rb`](Casks/pwe-mac-monitor.rb) and is published to
[kenshinice-ai/homebrew-tap](https://github.com/kenshinice-ai/homebrew-tap).

### Upgrading

From 1.9 the app can update itself. Right-click the wing and choose **Check for Updates…**, or
turn on **Update Automatically**: once a day it fetches the update list from pwestudio.site, a new
version downloads by itself, and it installs when you quit the app. The app asks once, on its
first launch; until you say yes there or turn it on in the menu, it makes no request at all. A
check is one request, and what it says about itself is the app's name and version — no macOS version, no hardware, no identifier. A version installs only if it carries PWE's update signature and our Developer ID.

If you installed with Homebrew, either let the app update itself or use Homebrew — a plain
`brew upgrade` compares the app's own version, and replaces only a copy older than the cask
(Homebrew 6.0.0 on). To let Homebrew do it now:

```bash
brew upgrade --cask --greedy kenshinice-ai/tap/pwe-mac-monitor
```

If Homebrew answers *"the latest version is already installed"* while the menu bar still shows the
old build, your copy of the tap is stale — Homebrew does not re-fetch a third-party tap on every
command:

```bash
brew update && brew upgrade --cask --greedy kenshinice-ai/tap/pwe-mac-monitor
```

The cask quits the running app before replacing it, which a menu-bar app needs: otherwise the
bundle is swapped underneath the running process and the old version stays in your menu bar until
the next login.

Downloaded the `.dmg` instead? Quit it from the menu bar first, then drag the new one across.

### Uninstalling

With Homebrew, `brew uninstall --zap --cask pwe-mac-monitor` removes the app and its settings. By hand:

1. Turn off **Launch at Login** in the wing's menu, if it is on. The tick is gone when you open the menu again.
2. Choose **Quit PWE Monitor**. The wing leaves the menu bar.
3. Drag PWE Monitor from Applications to the Trash.
4. To remove the settings too, delete these three in Finder (**Go › Go to Folder…**). Some may not exist:
   `~/Library/Preferences/au.com.pwe.macmonitor.plist`, `~/Library/Caches/au.com.pwe.macmonitor`, `~/Library/HTTPStorages/au.com.pwe.macmonitor`.

It installs nothing else: no helper, no background service, no kernel extension.

### Verifying a download

Releases are signed with a Developer ID certificate and notarised by Apple, so there is no
"unidentified developer" prompt to work around. To check a download yourself, from the folder you
downloaded into:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

```bash
spctl -a -t open --context context:primary-signature -vv PWE-MAC-MONITOR-*.dmg
```

The second should report `accepted` and `source=Notarized Developer ID`. Each release page lists
the expected SHA-256 as well, in case you took only the disk image.

### Requirements

macOS 14 (Sonoma) or later, on an Apple Silicon Mac. Intel is not supported and will not be: the
per-core residency and energy-model counters this app reads do not exist on Intel hardware.

## Build from source

```bash
git clone https://github.com/kenshinice-ai/pwemacmonitor.git
cd pwemacmonitor
./build.sh --run
```

The only requirement is the Xcode Command Line Tools (`xcode-select --install`). There is no Xcode
project and no package manager — `build.sh` calls `swiftc` directly and assembles the bundle.

```bash
./build.sh            # build/PWE Monitor.app
./build.sh --run      # build, then launch
./build.sh --dmg      # build, then package a disk image
```

`build.sh` picks up a *Developer ID Application* certificate by itself when one is installed, and
falls back to an ad-hoc signature when it is not — saying so plainly either way.

## Releasing

```bash
Tools/release.sh 1.0.1
```

Bumps the version, builds, signs, notarises, staples, asks Gatekeeper for its verdict, signs the
disk image for Sparkle, tags, publishes the GitHub release and updates the Homebrew cask. It
refuses to start unless the signing identity, the notarisation credentials and the update-signing
key are all present, rather than discovering that halfway through. Installed copies hear of the
release only once the update feed on pwestudio.site carries it; the script prints what the feed
needs and where it saved it.

Before a release that changes anything about updating, run `Tools/update-test.sh`: an old copy
finds a new one on a signed feed served from 127.0.0.1 and installs it. `--auto` needs no clicks;
without it you click through Sparkle's own window, which nothing else here can verify.

Before it builds anything to ship it runs four checks, and stops on the first that fails:

| Check | What it proves |
|---|---|
| `pwemon --updatecheck` | Update checks are off until turned on; a check names the app and its version in its User-Agent, with no macOS version, hardware or identifier; the feed and the key are the ones installed copies trust; the build has Sparkle in it. |
| `pwemon --portcheck` | Two hundred samples do not cost a Mach port. [Why that one exists](docs/sampling.md). |
| `pwemon --widthcheck` | The menu-bar figures keep one width through every reading each class of chip can show. |
| `Tools/thresholds` | Every band in the interface, across every reachable reading. |

After notarising — the app on its own, then the disk image, each stapled — and before it tags, it
asks one more question of the app inside the disk image: `../ship-check.sh` (shared by the PWE apps
in `07 TOOLS/`). It stops unless the app carries its own ticket, is signed by our Developer ID with
the hardened runtime and no entitlements, links only system libraries and the Sparkle framework
inside its own bundle, and has no local path, loopback or staging address in its strings beyond
the ones registered in `Tools/ship-check.profile`. Its summary goes first in the GitHub release notes.

> ⚠️ Run it with the Mac unlocked, and keep it unlocked until it finishes. With the screen locked
> `notarytool` cannot read its stored profile, and the script stops at preflight saying the
> credentials are missing. They are not missing: the keychain does not release them to a locked
> session. Met on 2026-10-10, releasing 1.6.0.

Two pieces of one-time setup are needed first, and only the account holder can do them because both
involve Apple credentials:

1. **A Developer ID Application certificate.** Enrolling in the Developer Program does not create
   one. In Keychain Access, *Certificate Assistant ▸ Request a Certificate From a Certificate
   Authority*, saved to disk; upload that CSR at
   [developer.apple.com/account/resources/certificates/add](https://developer.apple.com/account/resources/certificates/add)
   choosing **Developer ID Application**; double-click the downloaded `.cer`.
2. **Notarisation credentials**, stored once in the keychain:

   ```bash
   xcrun notarytool store-credentials pwe --apple-id you@example.com --team-id TEAMID
   ```

   It prompts for an app-specific password, which you create at
   [appleid.apple.com](https://appleid.apple.com) under *Sign-In and Security*.

`Tools/release.sh` is the only thing that publishes. CI (`.github/workflows/build.yml`) builds every
push to `main` as a check and stops there — it has no signing identity, so anything it produced
would be ad-hoc signed, and its token is read-only. It once
raced a release and overwrote a notarised disk image with an unsigned one, which is why it no
longer touches releases at all.

## Command line

The same binary is a CLI:

```bash
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --probe
```

```
Apple M4 Max · 64 GB · E4+P12 · GPU 40
CPU   20%  E 1997 MHz  P 4087 MHz  temp avg 46.8°C max 57.0°C
GPU   6%  338 MHz  temp 45.9°C
Power sys 22 W  cpu 10.0 W [pmp_histogram]  gpu 0.5 W  ane 0.0 W [clpc]  ram —
CLPC  cpu 9.0 W  gpu 0.5 W  ane 0.0 W  witness: agreed on an earlier run of this macOS build
SSD   30.0°C  r 2.9 MB/s  w 6.1 MB/s  used 874 GB / 2.0 TB
Fans  Fan 1 0 rpm, Fan 2 0 rpm
Mem   41.9 GB / 64.0 GB  swap 2.1 GB (in 0 B/s, out 0 B/s)  free 77%  pressure normal
Net   ↓ 19.1 KB/s  ↑ 40.0 KB/s  en0
Load  3.93  6.27  6.55
Batt  80% +0.0 W 29.3°C cycles 14
```

Brackets name where a power figure came from; `ram —` is a rail macOS 27 does not report every
second, printed as a dash rather than a zero. The `CLPC` line is diagnostics: the driver's own
counters as read, and whether the check that guards them has passed on this Mac
([why there is a check](docs/power-rails.md)).

`--json` emits one object per line, including every sensor, for piping into something else.
Add `--loop` to keep going, or ask for a fixed record:

```bash
pwemon --json --samples 60 --interval 2     # two minutes of this Mac, one object a line
```

If a reading is missing on your Mac, this says what the chip calls its cores, its frequency tables
and its power counters — the first thing a bug report about it needs, and how a new chip is fitted
without having one here:

```bash
pwemon --channels
```

If a temperature looks wrong, list the hottest sensors by name. Each line is one sensor, for
example `94.4  SMC  Tp1x`; run it while the machine is under the load that puzzled you:

```bash
pwemon --json | python3 -c 'import json,sys; L=json.load(sys.stdin)["sensor_list"]; [print("%6.1f  %-4s %s" % (s["value"], s["source"], s["name"])) for s in sorted(L, key=lambda s: -s["value"])[:20]]'
```

### A Mac we have not seen

One command gathers everything a report about an unfamiliar Mac needs: the counters
`--channels` prints, 45 seconds of readings boiled down to what each power rail and core tier did
and where each figure came from, the last full reading, and the twenty hottest sensors. Give the
GPU some work while it runs — a video, a game, a render — so the check that guards the CLPC
figures has something to judge:

```bash
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --report
```

From 1.10, **Save a Report…** in the settings menu does the same and saves it as a text file.

It fits on one screen. On a Mac in a shop — an M5 Pro, an M6, an M5 Ultra, anything not yet in
[the list of tested chips](docs/power-rails.md) — that is the whole visit:

1. Download the disk image from [pwestudio.site/macmonitor](https://pwestudio.site/macmonitor) and
   double-click it. Leave the app where it is: nothing needs installing or opening.
2. Open Terminal and run it from the disk image:
   `"/Volumes/PWE Monitor/PWE Monitor.app/Contents/MacOS/pwemon" --report`.
3. Play a video full-screen while it runs.
4. Photograph the screen when it ends, scrolling up once if the counters run off the top.

Before you leave, eject the disk image and move the download to the Bin. The report only reads:
it leaves no preference or file behind, so there is nothing else to remove.

A rail or a level that was not read is never a number you can mistake for a reading: `--probe`
prints a dash, and in JSON `power.readable` says which rails were measured and
`memory.pressure_level` is `null` when macOS did not answer. The older keys are unchanged —
`memory.pressure` is the free-memory percentage it always was, and nothing is graded on it now.

## What it costs to run

Measured on an M4 Max under macOS 27.3.1, panel closed, default 2-second refresh, full menu-bar
text, over 60 s with `proc_pid_rusage`: **about 2 % of one core** (1.9.1 after a week of running,
2026-12-30), and about 55 MB once the panel has been opened. macOS decides which cores it runs on:
the same work on faster ones read 0.9 %.

About 12 ms of CPU per sample is the sampler (`Tools/bench`, on the app's own queue and spacing);
about as much again is the menu bar being redrawn with the new figures. A longer interval costs
proportionally less.

Four findings shaped that, and each contradicted the obvious guess:

- **IOHID costs about 0.22 ms per sensor per read** — 45 ms for a full sweep of ~200 services. The
  client and service list are built once, and only the sensors actually consumed (SSD, battery) are
  read each sample. The full sweep runs only while the sensor panel is open.
- **SMC exposes ~190 temperature keys**, many of them on parked clusters reporting an exact 40.0 °C
  placeholder, zero, or a sub-ambient value. Keys are kept by type and the live subset is
  re-classified every 10 s. Checked against a full sweep: identical maximum and average.
- **The process table is a quarter of a sample** — 5.3 ms for 1,500 processes on an efficiency
  core. It runs every sample while the panel is open and every ten seconds while it is closed.
- **A tight loop is the wrong benchmark.** It runs on a performance core at full clock, where the
  app's queue is given an efficiency core at idle speed: the same sample read 8.9 ms in a loop and
  19.7 ms in the app. The figures this section used to quote came from such a loop.

[What each source costs, the leak that ended the app after six days, and three readings that were
wrong until 1.6.0, are in `docs/sampling.md`](docs/sampling.md).

## How it is put together

```
Sources/Core/          the sampler — no UI, usable on its own
  CFHelpers.swift        sysctl, IORegistry and dlopen plumbing
  IOReport.swift         private libIOReport.dylib subscription
  SMC.swift              AppleSMC key protocol
  IOHID.swift            IOHIDEventSystemClient temperature sensors
  SocInfo.swift          chip identity and DVFS frequency tables
  SystemStats.swift      memory, disk, network, battery, processes
  Sampler.swift          one Snapshot per interval
Sources/App/           the interface
  Theme.swift            brand tokens and the golden-ratio scale
  BrandMark.swift        generated wing geometry — see Tools/import_wing.py
  Monitor.swift          sampler thread, history, settings
  StatusIcon.swift       menu-bar glyph
  DashboardView.swift    the popover
  Install.swift          first-run install helper
  Updater.swift          updates, with Sparkle — and a stub when built without it
  App.swift              app delegate, menus, CLI
```

Spacing follows the Fibonacci scale (5 · 8 · 13 · 21 · 34), the popover is 377 wide and the history
window is 89 samples — the integer approximation of φ that the wing's own armature is built on.

### Development tools

```bash
"build/PWE Monitor.app/Contents/MacOS/pwemon" --snapshot docs          # render the UI to PNG
"build/PWE Monitor.app/Contents/MacOS/pwemon" --popover-test           # popover sizing check
"build/PWE Monitor.app/Contents/MacOS/pwemon" --portcheck              # 200 samples must not cost a Mach port
Tools/compare-rails.sh                                                      # every rail against powermetrics (asks for sudo)
PWEMON_PRESSURE=warning "build/PWE Monitor.app/Contents/MacOS/pwemon" --snapshot /tmp/p   # the panel under memory pressure
swiftc -O Sources/Core/*.swift Tools/bench/main.swift -o /tmp/b && /tmp/b        # what a sample costs
swiftc -O Sources/Core/*.swift Tools/thresholds/main.swift -o /tmp/t && /tmp/t   # threshold sweep
swiftc -O Tools/loccheck/main.swift -o /tmp/l && /tmp/l .                   # string tables
```

`loccheck` runs as part of `build.sh`. English lives at each `L("key", "English")` call site, so
`Resources/en.lproj` is generated from the source and `Resources/zh-Hans.lproj` is the only table
maintained by hand; the build fails on a key that is used but not translated, or translated but no
longer used. There is no Xcode project here to run `genstrings`, and a missing key surfaces as one
English row inside an otherwise Chinese panel — the kind of defect that survives a demo and ships.

`--snapshot` renders the dashboard and every menu-bar style in both appearances without needing
screen-recording permission, and reports the popover height from the first layout pass against the
settled one. Append `-language en` or `-language zh-Hans` (the `UserDefaults` argument domain) to
render either language without changing your own setting. `--popover-test` opens a real `NSPopover` off-screen and prints its height over time —
a single stable number is a pass. Add `--demo` to substitute placeholder process names and IP
address when producing images for documentation.

Two macOS traps are worth repeating, since both produced bugs that looked like something else:

- `NSHostingController` does not publish `preferredContentSize` unless you set
  `sizingOptions = [.preferredContentSize]`. `NSPopover` sizes itself from exactly that, so without
  it the dashboard opens cropped to the popover's own 320 pt default while the SwiftUI view is a
  perfectly correct 937 pt. Measuring the hosting *view* proves nothing here.
- SwiftUI does not hit-test a `.fill(.clear)` shape. A button whose unselected background is clear
  is only clickable on its glyphs, so clicks take focus and then cancel. Use `.contentShape()`.

## Credits

**This project stands on [macmon](https://github.com/vladkens/macmon) by
[vladkens](https://github.com/vladkens).** The Apple Silicon telemetry in `Sources/Core` is a Swift
port of macmon's Rust implementation — the IOReport channel handling, the SMC key protocol, the
residency maths and the per-chip quirks were all worked out there first, and the CLPC report IDs
that bring the Neural Engine's power back on macOS 27 are its table. If you want the same data in a
terminal, use macmon.

[Stats](https://github.com/exelban/stats) by exelban is the reference every macOS system monitor is
measured against, and shaped what this one chose to do differently.

Full notices, including the SIL Open Font License for the bundled typefaces, are in
[THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Support

PWE Monitor is free and will stay that way: nothing is locked, and the app never asks. If it has
earned a place in your menu bar, [pwestudio.site/support](https://pwestudio.site/support) says how
to give something back — one page for every free PWE tool. The most useful thing is often a report
from a Mac we do not have: open an issue with what `pwemon --report` prints.

## Licence

Source code: [MIT](LICENSE).

The PWE wing mark, the PWE and Paradise Production names, and the application icon
are **not** covered by that licence. Fork and redistribute freely — but replace
`Sources/App/BrandMark.swift` and the app name with your own, so nobody mistakes your build for an
official one. Details in [LICENSE](LICENSE).

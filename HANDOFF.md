# PWE Monitor · 交接

这份文件只放在等人的事和排着要做的事。项目怎么工作，看 `README.md` 和 `docs/`；发版用 `pwe-release` skill。

## 阶段

- **[阶段] 维护** — 下一步：收 1.10 和 1.11 的使用反馈，有问题再修 · 负责：PWE Monitor 会话 · 卡在：无 · 自 2026-12-30

## 等 Lee

没有。

## 自动更新（1.9.0，2026-11-28 发布并上线）

Lee 2026-11-28 定：改用 Sparkle 自动更新。做法在 `../AUTO-UPDATE.md`，Monitor 遇到的问题记在它的 §2.1。

1.9.0 的进度（2026-11-28）：

- 已做：合并、`Tools/update-test.sh --auto --notarize` 通过、`Tools/release.sh 1.9.0`、发布后回下核对、把值交给工具站会话。
- 已做：工具站部署（Lee 2026-11-28 在「PWE Tools AI 设计」会话里说「部署 推送」；Cloudflare Pages 部署 `b7457b6e`，站点仓库 `db848ad`）。
- 已核对（PWE Monitor 会话，2026-11-28，见下面「线上实测」）。

以后每次发版照这个顺序做，负责人 PWE Monitor 会话：

1. 运行 `Tools/update-test.sh --auto --notarize`（只在改过更新相关的代码时）。期望：最后一行是 `✓ update test passed`，上面有 `source=Notarized Developer ID`。
2. 运行 `Tools/release.sh <版本>`。期望：预检印出 `✓ update-signing key matches SUPublicEDKey`，之后印出 `✓ signed for Sparkle`。
3. 把 `build/PWE-MAC-MONITOR-<版本>.sparkle.txt` 的四行交给「PWE Tools AI 设计」会话。期望：对方回复 `_release.js` 的 `macmonitor` 条目已有 `build`、`edSignature`、`length`。
4. 请 Lee 在工具站会话里说「部署」。期望：`curl -s https://pwestudio.site/updates/macmonitor.xml` 里有新的 build 号。

> ⚠️ 第 2 步发布之后，不要改动或重新生成那个 DMG。
> 改了，装着旧版的人会下载到一个签名对不上的文件，Sparkle 拒绝安装。
> 原因：更新签名是对 DMG 的每个字节算的，工具站部署时还会再核对一次。

事实（2026-11-28 本机实测，测试版 1.8.99 build 22，已公证）：

- 构建：`build.sh` 找到 Sparkle 就链接并放进 `Contents/Frameworks/`；找不到就构建一个没有更新器的 App（CI、单独克隆）。`Tools/release.sh` 不放行后一种。
- 签名和公证：Sparkle 的 `Autoupdate`、`Updater.app`、framework 先签，再签 App。Apple 接受了 App 和 DMG；`ship-check` 通过，4 个 Mach-O。
- 更新：1.8.1 的测试副本在 127.0.0.1 的已签名清单上找到新版，退出时装好。`spctl -a -vv` 输出 `accepted`、`source=Notarized Developer ID`。
- 请求：取清单和下载各一个 GET，`User-Agent: PWE Monitor/1.8.1 Sparkle/2.9.6`，另有 `Accept-Language`。没签名的清单被拒。
- 旧开关：以前开着「自动检查」的人，升级后只检查、不自动下载，菜单项仍叫「自动检查」。关掉再打开，才是「自动更新」。
- Sparkle 的窗口（Lee 2026-11-28 用 `Tools/update-test.sh` 点过）：「检查更新…」弹出 1.9.0.99，点「Install Update」后测试副本退出再回来，版本是 1.9.0.99（23），签名核对通过。窗口开着时羽翼一直在动。
- 正式的 1.9.0 上点「检查更新…」（Lee 2026-11-28）：去线上清单问了一次，回答没有更新的版本。
- 线上实测（2026-11-28，部署之后）：
  - 清单 `https://pwestudio.site/updates/macmonitor.xml` 返回 200，写着 build 22、1.9.0。`sign_update --account pwe-tools --verify` 通过。
  - 站点上的 DMG 是 1,912,660 字节，校验和 `3eef4045…f6022551`，和 GitHub release 的一致，更新签名核对通过。
  - `/app/check` 对 1.8.1 的 `macmonitor` 回答 1.9.0。
  - 一个测试副本（1.8.98 build 21，带 Sparkle，没有设 `PWE_UPDATE_FEED`）在线上清单找到 1.9.0，退出时装好。
    装好的副本：`spctl` 输出 `source=Notarized Developer ID`，票据在，CDHash `2ca03402…` 和发布的 DMG 里的 App 相同。
  - 装着 1.8.1 及更早的人要手动下载一次（或 `brew upgrade --cask`）：那些版本没有 Sparkle，只会提醒。
- Homebrew：tap 里的 cask 已是 1.9.0，带 `auto_updates true`（2026-11-28 读 tap 确认）。
- 产品页的隐私说明由工具站会话改，要和这个版本同一次上线。要点已发给那个会话（2026-11-28）。

## 排着要做的

- **1.10.0 已上线（2026-12-30，部署 `c033c3d1`）。** PWE Monitor 会话核对过线上：清单是 1.10.0 build 25，清单和 DMG 的更新签名都通过，两个下载地址的 sha256 都是 `b7f1e763…`，公证有效。Lee 的 Mac 当天用 Homebrew 从 1.9.2 升到 1.10.0，签名和设置都正常。没核对：线上清单让旧版自动更新到 1.10.0。
- **1.10.0 没有经过真机试（Lee 2026-12-30 定：「1.10 直接发」）。** 有人报下面这些的问题，先看这里。
  - 只有自动检查或看过图的：真的熄屏再点亮；第一次打开时问完更新、面板接着弹出；菜单里存一份报告；复制后的勾；没有羽翼时面板开在单独窗口；从 DMG 搬到「应用程序」后只留一个羽翼。
  - 核对过的（2026-12-30）：编译、loccheck 177 个键、thresholds 114218 条、`--portcheck`、`--popover-test`、`--dark-test`；`Tools/update-test.sh --auto --notarize` 通过；再次打开 app 会出面板；更新询问的弹窗和「自动更新」按钮。
- **1.11.0 已上线（2026-12-30，部署 `c1838e2b`）。** PWE Monitor 会话核对过线上：清单是 1.11.0 build 26，清单和 DMG 的更新签名都通过，两个下载地址的 sha256 都是 `69422541…`，公证有效。Lee 的 Mac 当天用 Homebrew 升到 1.11.0，签名和设置都正常。没核对：线上清单让旧版自动更新到 1.11.0。
- **1.11.0（Lee 2026-12-30：「定宽放进下一版」「发1.11」）。** 没有在带刘海的内建屏上看过；有人报图标被刘海挡住，先看这里。
  - 菜单栏数字定宽：完整样式 118 → 140 pt，紧凑样式 86 → 101 pt（Max、Ultra）；其他芯片是 137 和 97 pt。
  - 9.95–9.99 W 显示成「10 W」，以前是「10.0 W」，面板里也一样。
  - 新检查 `pwemon --widthcheck`，发版脚本会跑。2026-12-30 通过。
- **打开数据源用了 162 ms**（`--report`，2026-12-30，机器正忙）。超过 150 ms 才值得挪到后台，要在空闲时再量。app 每次启动也会写进系统日志，类别 `launch`。
- **1.9.2 已上线（2026-12-30，部署 `a858ecc2`）。** PWE Monitor 会话核对过线上：清单是 1.9.2 build 24，清单和 DMG 的更新签名都通过，两个下载地址的 sha256 都是 `eb042aae…`，公证有效。没核对：装着 1.9.1 的机器自动更新到 1.9.2（Lee 的 Mac 已用 Homebrew 装上 1.9.2）。
- **1.9.2 没有经过真机试（Lee 2026-12-30 定：直接发）。** 没试过的：开机启动的开、关、在系统设置里移除；VoiceOver 打开设置；Control 点羽翼；启动头五秒。有人报这几样的问题，先看这里。
- **M5 Pro 只显示 GPU 一条电源轨。** 同日店里 MacBook Pro M5 Pro（P10 + S5）CPU、ANE 都没有。可能是证人在空闲时不判，也可能 M5 Pro 的 CLPC 驱动不在表里。未核实。1.9.1 发布后，下次去店里照 README「A Mac we have not seen」跑一次 `pwemon --report`，拍一张照，就分得清。同一张照片也回答 M6 的 `pmgr-child` 频率表和 M5 Ultra 的 CLPC 驱动。负责人 Lee。
- **同类软件里值得做的（2026-12-17 读的 macmon、Stats、mactop 的 GitHub）。** 按价值排：
  1. 从 CLPC 读回 DRAM 功耗（macmon 0.12.0 起，表里 index 26）。要先在本机和 `powermetrics` 对照，需要 Lee 输一次 sudo 密码。
  2. Super 核芯片上 `Tm` 可能是 Performance 核的温度（mactop #166，M5 Max 实测）；台式机 `PSTR` 为零时 macmon 退到 `PDTR`、`PD0R`。我们没读这几个键。`--report` 会把它们印出来，等店里的数据再定。
  3. 进程列表里的 GPU 占用（Stats 3.0.24、macmon #150，不要 root）。中等工作量，长命令缓冲会算到 WindowServer 头上。
  不做：历史数据库、远程监控、警报、风扇控制、桌面小组件、按进程估算的功耗（是估算，不是测量）。
  已经处理过的：M5 Max 的直方图在 `PMP0` 组里，1.7.x 已核实并决定不用（`docs/power-rails.md`）。
- **pwe-house 的 Monitor 案例图还是 1.5 的面板。** 1.6.0 改了网络卡片，并把负载挪到核心条下面（2026-10-10）。那张图在 paradise-production 仓库，由那边的会话重拍；`docs/dashboard-*.png` 已是新图。
- **产品页的循环和短片录的是 1.5.2 的面板。** 和 1.6.0 相比，核心条下面少一个「负载」读数；网络卡片在片子里本来就隐藏。差别很小。下次因为别的原因重录时一起更新，不为这一处单独重录。

## 已核实（2026-11-09，Apple 店实机照片）

- 1.8.0 在两种 M6 iMac 上识别正确：「Apple M6 · E6 + P4 + S2 · GPU 12」（两个风扇）和「E5 + P3 + S2 · GPU 10」（一个风扇）。三档频率都有读数（E 1.02–1.26、P 2.00–3.62、S 2.00–3.46 GHz），落在 macmon 实测范围内（E 972–2940、P/S 1440–4788 MHz）。没有电池卡片。CPU 功耗有读数（0.1 W），来源未看到。
- M3 iMac 渲染时 CPU 到 101 °C（2026-11-11，Lee 截图）：风扇停在约 2600 rpm，和空闲时几乎一样；系统热状态一直 Nominal。判断是 Apple 的静音策略，不是故障：先让芯片热，到系统要降频才加转速。M4 Max 上测过 105–117 °C 也只到 `fair`（`docs/thermal-verdict.md`）。结论行写「CPU warm · 101°C」符合设计（95 °C 起琥珀）。
- M3 iMac 渲染中的传感器排行（2026-11-11，Lee）：前 20 个全是 `Tp…`，107–116 °C，其中 18 个在 111–116 °C。是整片区域都热，不是单个离群的键，也不是把别的传感器算成了 CPU。读数是真的。这是我们在 Apple 芯片上见过的上沿（M4 Max 实测 117 °C 时系统才到 `fair`）；系统热状态 Nominal，没有降频。
- 未核实：Performance 档是否真和 Super 档共用频率表。照片里的读数和这个推断一致，但证明不了；要 `--channels` 的 `pmgr-child` 那几行。

## 1.7.1（2026-10-14 发布）

内容和依据在 `docs/power-rails.md` 最后一节。

在 M3 iMac 和 M5 Max Mac Studio 上各做一次核对，负责人 Lee：

1. 用 Homebrew 或 app 内更新装上 1.7.1。期望：`pwemon --probe` 第一行之前没有报错，关于窗口写 1.7.1。
2. 让 GPU 忙 1 分钟以上（M5 Max 上跑 LM Studio 即可）。
3. GPU 还忙着的时候，运行 `"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --probe --samples 45 | grep Power | tail -3`，约 45 秒。
   期望：最后几行出现 `cpu … [clpc]` 和 `ane … [clpc]`。
   如果是 `[clpc_pending]`：这 45 秒里 GPU 的 30 秒平均没到 1.5 W，证人没有判。
   如果是 `[clpc_refused]`：证人判了，两个 GPU 计数器对不上。
   只跑 3 个样本不够：新进程要自己看满 30 秒才判，除非菜单栏里的 app 已经判过并记住。
4. 如果仍是 `cpu — [none]`，运行 `pwemon --channels`，把输出贴回来。
   这说明 GPU 证人在那颗芯片上没通过；面板和 1.7.0 一样，没有显示错的数。

未核实：CLPC 的 CPU 读数在 M3 和 M5 Max 上的准确度。原因：没有在那两台上和 `powermetrics` 对照。M4 Max 上它满载偏高 5.7 %。

同一批截图里看到、这一版没有动的：

- `Snapshot.powerEnvelope` 对 Max 写的是 140 W，M5 Max 台式机在负载起来的那一秒读到 167 W，结论行于是写「Power warm · 86% to its limit」。86 % 是画法的封顶值，不是量出来的比例。稳定负载时读 102 W，不触发。
- M5 Max 上整机 102 W、GPU 51 W、CPU 占用 2 %，中间约 50 W 没有对应的电源轨。未核实是哪一部分。

## 已定

- 不支持 Intel Mac（Lee 2026-12-09）。理由：Apple 芯片独有的读数（频率、核心分档、三条电源轨、ANE）在 Intel 上都没有；Intel 平台在退场；没有测试机。README 的「Intel is not supported and will not be」照旧。

- 支持与致谢跟 PWE Lumen Bar 的决定一致（Lee 2026-10-14，见 Lumen Bar `HANDOVER.md` §六）：所有免费 PWE 工具共用 `pwestudio.site/support`；app 里只有菜单一个入口，不弹窗、不计天数、不锁功能；`FUNDING.yml` 指向同一页。GitHub Sponsors 整个 PWE 共用一个，开通后加到支持页，由 Lumen Bar 的「等 Lee」跟踪，这里不重复。

- `--panel-window` 留在源码里（Lee 2026-10-10）。它把面板放进一个不抢焦点、不会自己关的窗口，录片用；app 里没有入口。
- 短片 Lee 看过（2026-10-10）。页面循环已上 pwestudio.site/macmonitor。短片本身还没发到任何地方。
- 1.6.0（2026-10-10）：结论在 95 °C 附近来回跳的问题已加迟滞，回落到 92 °C 才放开；产品页「负载上来，外侧的羽毛先转琥珀」已改成按热量说。记录在 `docs/thermal-verdict.md`。
- 1.6.0 修掉的端口泄漏、三处读数不准和实测占用，记录在 `docs/sampling.md`。发版脚本会先跑 `pwemon --portcheck`。
- 1.6.0 于 2026-10-10 发布：GitHub release、cask、pwestudio.site 的安装包与更新端点都是 1.6.0，发布后的安装包回下核对过校验和与 Gatekeeper 结论。
- 1.9.1 于 2026-12-17 发布（build 23）：`pwemon --report`；CPU / GPU 偏热而系统没降速时，结论行的悬停说明会讲；外部审查（Astra 2026-12-16，报告在 `PWE-Desk/docs/astra/reports/pwemacmonitor.md`）的四条都修了——替换安装先复制好新副本再动旧的、读不到磁盘容量时显示「—」、磁盘速率按每个驱动器算、发版脚本要求在 main 上且不落后于 origin。GitHub release 和 cask 是 1.9.1，回下核对过校验和（`34b1c5d8…dd01adac`）与 Gatekeeper 结论；成品检查通过，4 个 Mach-O。「新副本打不开」那条路径没测（要弄坏真安装）。工具站 2026-12-17 部署（Lee 在「PWE Tools AI 工具站总台」会话说「部署」）：更新清单是 1.9.1 / build 23，站点安装包校验和一致，更新签名用 `sign_update --verify` 对线上文件核过，`/app/check` 对 1.9.0 答 1.9.1。Lee 2026-12-17 在 MacBook Pro 上从 1.9.0 自动更新到 1.9.1：装好的副本是 1.9.1（23），`spctl` 输出 `source=Notarized Developer ID`。
- 1.9.0 于 2026-11-28 发布（build 22）：第一个带 Sparkle 自动更新的版本。GitHub release 和 cask 是 1.9.0，回下核对过校验和（`3eef4045…f6022551`）、Gatekeeper 结论（`source=Notarized Developer ID`）和更新签名（`sign_update --verify` 通过）；成品检查通过，4 个 Mach-O。站点安装包、`/app/check` 和更新清单还是 1.8.1 或不存在，等工具站部署。
- 1.8.1 于 2026-11-11 发布：iMac（有内建屏、没有电池）的功耗上限按 78 W 判，空闲不再误报「Power warm」；ANE 一次采样缺读数时沿用上一次的，最多 15 秒。依据在 `docs/thermal-verdict.md`「The iMac is its own row」和 `docs/power-rails.md` 最后一节。GitHub release、cask、站点安装包与更新端点都是 1.8.1，回下核对过校验和（`ba51aa21…3bc0fb553`）与 Gatekeeper 结论；成品检查通过。内建屏检测与面板都已在 Lee 的 M3 iMac 上核实（2026-11-11，32 W 不再判琥珀）：`pwemon --channels` 打印 `Power class   iMac, 78 W — battery no, built-in screen yes`。
- 1.8.0 于 2026-10-29 发布：支持 M6 的三档核心，频率表也会去 `pmgr-child` 找（方案 38，照 macmon 的推断写，未在 M6 实机上验证）。第一个走完新发版流程的 Monitor 版本：app 本身带票据，成品检查摘要在 release 说明里。GitHub release、cask、站点安装包与更新端点都是 1.8.0，回下核对过校验和（`9d743a1d…d021c686`）与 Gatekeeper 结论；装上的副本 `stapler validate` 通过。
- 发版流程 2026-10-18 起：`build.sh --dmg` 先公证、装订 app 本身，再做 DMG；`Tools/release.sh` 在打 tag 前要求 DMG 里的 app 带票据、`../ship-check.sh` 通过，并把检查摘要放进 release 说明。用 1.7.6 的代码实跑过一遍（未发布）。之前装上的副本没有票据，下次发版后才有。
- 1.7.6 于 2026-10-16 发布：修 1.7.5 的进程卡片标题在面板打开时出现蓝色焦点框；CPU / GPU 过热时结论行报温度，不再报封顶的「86% to its limit」。GitHub release、cask、站点安装包与更新端点都是 1.7.6，回下核对过校验和（`85175879…3d6faa2`）与 Gatekeeper 结论。
- 1.7.5 于 2026-10-14 发布：点进程卡片标题在 CPU / 内存排序间切换，选择保持到内存压力级别变化（Lee 要求）。GitHub release、cask、站点安装包与更新端点都是 1.7.5，回下核对过校验和（`566a029c…88bd6d6e`）与 Gatekeeper 结论。
- 1.7.4 于 2026-10-14 发布：菜单里的「支持 PWE…」；`FUNDING.yml`；产品页的支持按钮，以及更正「没有更新检查」那句。GitHub release、cask、站点安装包与更新端点都是 1.7.4，回下核对过校验和（`881bbb3f…779a32aca`）与 Gatekeeper 结论。`pwemacmonitor` 和 `pwepcmonitor` 的 Sponsorships 开关已打开（Lee 2026-10-14），Sponsor 按钮指向支持页。PC MONITOR 的支持入口已推送，CI 编译通过（运行 38560046515），下次发版带上。
- 1.7.3 于 2026-10-14 发布：GPU 证人允许 CLPC 偏高（依据是 M3 上的 `powermetrics` 对照，CLPC 的 CPU 读数与之逐秒吻合）。GitHub release、cask、站点安装包与更新端点都是 1.7.3，回下核对过校验和（`12cccc42…3737ec741`）与 Gatekeeper 结论。
- 1.7.2 于 2026-10-14 发布：`--probe` 和 `--json` 印出 CLPC 读数与证人状态；功耗结论报瓦数；台式机不再当成有电池。GitHub release、cask、站点安装包与更新端点都是 1.7.2，回下核对过校验和（`c4b05bf2…f447cbe1`）与 Gatekeeper 结论。
- M5 Max Mac Studio 上 1.7.1 的 GPU 证人已通过（2026-10-14）：CPU 8.7 W、ANE 都读 CLPC。
- M3 iMac 上 1.7.3 的 GPU 证人已通过（2026-10-14）：`GPU pair: CLPC 1.79 W, Energy Model 1.11 W — agrees`，CPU 6.3 W 读 CLPC。三台机器（M4 Max、M5 Max、M3）现在都显示 CPU 和 ANE 功耗。
- 1.7.1 于 2026-10-14 发布：GitHub release、cask、pwestudio.site 的安装包与更新端点都是 1.7.1，回下核对过校验和（`f232354f…19450d60`）与 Gatekeeper 结论。
- 1.7.0（2026-10-12）把 32 号和 33 号方案合在一起做了（Lee：1.7 和 1.8 一起做）。内存只认系统的三态，已用比例不再触发任何颜色（Lee 定）；CPU 功耗保留直方图，GPU 保留 Energy Model，CLPC 只用来恢复 ANE，并带证人——依据是当晚和 `powermetrics` 的两次对照，记录在 `docs/power-rails.md` 和 `docs/thermal-verdict.md`。
- 每次 macOS 更新后照 `docs/power-rails.md` 的「After a macOS update」三步核对 CLPC 的表。不核对也不会出错：证人会让 ANE 自己消失，回到 1.6.0 的样子。
- Swap 换出速率没有在真实内存压力下验证过（换入验证了，峰值 166 MB/s）。两者是同一对计数器、同一种算法。

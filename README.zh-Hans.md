<div align="center">

# PWE Monitor

**Apple 芯片 Mac 的菜单栏硬件监视器。**
一个自包含的 App —— 不装 Homebrew,没有后台守护进程,不需要任何运行时。

[![下载](https://img.shields.io/badge/%E4%B8%8B%E8%BD%BD-%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC-0E1729?style=flat-square)](https://github.com/kenshinice-ai/pwemacmonitor/releases/latest)
[![macOS](https://img.shields.io/badge/macOS-14%2B-A16207?style=flat-square)](#系统要求)
[![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1–M6-A16207?style=flat-square)](#系统要求)
[![License](https://img.shields.io/badge/license-MIT-0E1729?style=flat-square)](LICENSE)

*PWE · 天域出品*

[English](README.md) · **简体中文**

<img src="docs/menubar-full-dark.png" alt="菜单栏读数" width="285">

<img src="docs/dashboard-zh-dark.png" alt="面板,深色" width="330"> <img src="docs/dashboard-zh-light.png" alt="面板,浅色" width="330">

</div>

---

## 它显示什么

全部读数在一页里,每 1–5 秒刷新一次。

| 数据源 | 指标 |
|---|---|
| **IOReport** | 每一种 CPU 核心的逐核频率与占用(M1 到 M5 两种,M6 三种)· GPU 频率与占用 · CPU / GPU / 神经网络引擎 / DRAM 功耗 |
| **SMC** | CPU 与 GPU 裸片温度 · 风扇转速与上限 · 整机功耗 |
| **IOHID** | 固态硬盘(NAND)温度 · 电池温度 · 全部 PMU 裸片传感器,约 200 个 |
| **Mach / sysctl / IOKit** | 内存(应用、联动、已压缩、交换及其读写速率、macOS 自己给的压力级别和它持续了多久)· 硬盘容量与吞吐 · 网络吞吐与地址 · 负载 · 电池电量、充放电、循环次数与健康度 · 进程占用（平时按 CPU 排，macOS 报内存压力时按内存排；点卡片标题可换成另一种排序） |

其中两项值得单独说,因为大多数菜单栏监视器没有:

- **芯片的瓦数去了哪里。** 核心行下方那条堆叠电源轨按路拆分计算功耗 —— CPU、GPU,在 macOS 26
  及更早版本上还有神经网络引擎与 DRAM —— 读自苹果自己的计数器,不是估算出来的。macOS 27 把 CPU、
  ANE、DRAM 的能耗计数器改成每隔几分钟才更新一次;CPU 这一路改从每秒更新的按簇功率直方图恢复,
  神经网络引擎改读 CLPC 驱动自己的计数器,DRAM 则不显示,而不是显示成 0。没有这组直方图的芯片
  (M3、M5 Max)上,CPU 这一路也读 CLPC,前提是 GPU 的两个计数器先对得上。每一路都在 M4 Max 上和
  苹果的 `powermetrics` 对照过;M3 和 M5 Max 这条路还没有。[具体做法与对照结果](docs/power-rails.md)(英文)。
- **逐核驻留率。** 每一根柱子是一个物理核心,按频率加权,不同种类的核心分组显示(M6 分三组)。
  悬停可看该核的确切频率。平均负载就写在这排柱子下面 —— 它说的正是有多少线程在用、在等这些核心。

网络卡片画出与上方曲线同一时间窗里的流量,下面是构成它的上行、下行两个数字。只统计这台 Mac
自身的网口(以太网与 Wi-Fi),经过 VPN 或中继的同一批字节不重复计。

## 一句话的结论

羽翼把五个通道精确地表达出来,但它不说话。品牌字下面那一行就是它对应的话 ——
「五个通道均平稳」、「内存压力警告 · 6 分钟 · 另有 2 项」,或者「功耗偏高 · 185 W」。VoiceOver 读到这个标记时
念的也是这句。它是整个面板里唯一在其他一切都安静时仍带颜色的一行,因为**颜色在这个界面里的
意思就是「看这里」**。

这一行说芯片热了（「CPU 偏高 · 108°C」），而 macOS 还没有给它降速时，把指针停在这一行上会看到说明：
macOS 判定热状态为「正常」，芯片仍在全速运行。等 macOS 真的降速了，这一行本身会先写「性能已受限」。

## 语言

English 与简体中文。默认跟随你的 Mac;设置菜单里的**语言**可以覆盖它 ——
这一条是必要的,因为相当多的中文用户是刻意把 macOS 跑在英文下的。

两种语言下都保持英文的有五类:品牌字、五个通道键 `MEM SSD PWR GPU CPU`、
电源轨 `CPU GPU ANE DRAM`、单位,以及 `--probe` 和 `--json` 打印的一切 ——
最后一项是机器接口,翻译它会让所有读取它的脚本失效。

## 菜单栏

左键点开面板,右键打开设置。

| | |
|---|---|
| <img src="docs/menubar-icon-dark.png" width="90"> | **仅羽翼** —— 标记本身就是仪表 |
| <img src="docs/menubar-compact-dark.png" width="176"> | **功耗 + 温度** |
| <img src="docs/menubar-full-dark.png" width="237"> | **CPU + 功耗 + 温度** |

每个数字都按最长的读数留好位置，功耗从 9.9 跳到 10 的时候，旁边的图标不会跟着动。

### 它适配你手上这台 Mac

显示哪些卡,由机器实际有什么决定,启动时判断一次:Mac mini、Studio、iMac 没有电池卡,
温度卡里也没有电池行;MacBook Air 没有风扇卡。剩下的卡两两配对,多出单独一张就横跨整行 ——
所以没有哪台 Mac 会一辈子挂着一张写着「无」的卡;在**面板内容**里关掉一张卡,其余的会重新排版,
不会留下空洞。

| MacBook Pro | Mac mini · Studio · iMac | MacBook Air |
|---|---|---|
| <img src="docs/dashboard-zh-dark.png" width="220"> | <img src="docs/dashboard-desktop-zh-dark.png" width="220"> | <img src="docs/dashboard-fanless-zh-dark.png" width="220"> |

设置菜单里还有**刷新间隔**(1–5 秒)、**面板内容** —— 每一张卡,以及约 200 个 PMU 键的
传感器转储,每一项都可开关并记住 ——
**开机启动**、**语言**、**打开「活动监视器」**——看清是哪个进程占满了核心只是一半,
另一半是去处理它,而这个 App 刻意不具备结束进程的能力 —— 以及**复制诊断信息**,
把 `--probe` 的读数连同版本号和系统版本一起放进剪贴板,方便报障。**存一份报告…**把 `pwemon --report` 的输出存成文件，不用打开终端。

菜单栏太挤、羽翼被藏起来的时候，再打开一次 App：面板会自己出来；没有羽翼可挂，就放在单独的窗口里。
屏幕比面板矮时，底部会渐隐，并写出下面还有哪些卡片。

### 标记就是仪表

羽翼不是摆在读数旁边的装饰。它的五根羽毛各是一个健康通道 —— 内存、存储、功耗、GPU、CPU,
从底部最短的那根向外读。某个通道越接近上限,颜色就沿那根羽毛越往外走,
于是面板的头部不用你读任何一个数字就能告诉你**是哪个子系统**在吃力。

菜单栏里的羽翼只带一种颜色,不是五种:22 pt 下一根羽毛只有约一个点宽,五种色调在那里会糊成一片。
整体着色回答菜单栏唯一能回答的问题 —— 有没有出问题 —— 其余交给面板。
[完整的设计记录,包括最终定案的原型,在 `docs/wing-states.md`](docs/wing-states.md)(英文)。

一切正常时,标记按品牌标准的原样实心绘制。

### 颜色的含义

| 颜色 | 状态 | 触发条件 |
|---|---|---|
| *无 —— 正常字色* | 平稳 | 全部处于正常区间 |
| **琥珀** | 偏高 | macOS 因为发热降低了性能 · macOS 报告内存压力「警告」 · SSD ≥ 55 °C · 电池高于 38 °C，或用电池时低于 20% · 裸片或电源轨接近上限 |
| **珊瑚红** | 临界 | macOS 正在强制降温 · macOS 报告内存压力「严重」 · SSD 超出 68 °C 额定 · 电池高于 42 °C，或用电池时低于 10% |

珊瑚红只留给**判定** —— 由 macOS 或厂商规格认定「出问题了」的东西。我们自己拿阈值去卡的**量**
(裸片温度、瓦数)无论多高,最多到琥珀。这不是风格选择:被替换掉的那套阈值,在一台 M4 Max 上
连续 147 个采样点全判为「临界」,而 macOS 从未说到过 `serious`;日常浏览的峰值离红色只差 2.5 °C。
[实测数据与判定策略见 `docs/thermal-verdict.md`](docs/thermal-verdict.md)(英文)。

一个量转成琥珀之后,要明显回落才会放开 —— 裸片温度是 3 °C。所以一颗核心停在 95 °C 上下时,
羽翼不会跟着闪。

平稳的读数**刻意不着色**,用普通字色绘制,所以这个界面里出现颜色永远意味着*看这里* ——
隔着一段距离扫一眼就知道有没有需要处理的事。每个读数按自己的值分级:最热的核心和核心均温
各有各的判定,因为触发降频的是最热的那一个。

## 安装

### 下载

1. 从[最新发布](https://github.com/kenshinice-ai/pwemacmonitor/releases/latest)取 `.dmg`。
2. 把 **PWE Monitor** 拖进**应用程序**。
3. 打开它。它没有窗口 —— 在菜单栏里找那个羽翼。

### Homebrew

```bash
brew install --cask kenshinice-ai/tap/pwe-mac-monitor
```

Cask 源在 [`Casks/pwe-mac-monitor.rb`](Casks/pwe-mac-monitor.rb),发布在
[kenshinice-ai/homebrew-tap](https://github.com/kenshinice-ai/homebrew-tap)。

### 升级

从 1.9 起 App 可以自己更新。右键点羽翼，选**检查更新…**，或者打开**自动更新**：它每天向
pwestudio.site 取一次更新清单，有新版本就自动下载，在你退出 App 时安装。第一次打开时它会问一次；
在你同意或在菜单里打开之前，App 不发任何请求。一次检查只发一个请求，它写明的只有 App 的名字和版本号 ——
没有 macOS 版本，没有硬件信息，没有任何标识。只有带 PWE 更新签名和我们
Developer ID 的版本才会被安装。

如果你是用 Homebrew 装的，可以让 App 自己更新，也可以继续用 Homebrew —— 普通的
`brew upgrade` 会比较 App 自己的版本，只替换比 cask 旧的那份（Homebrew 6.0.0 起）。想现在就让 Homebrew 来更新：

```bash
brew upgrade --cask --greedy kenshinice-ai/tap/pwe-mac-monitor
```

如果 Homebrew 说*已经是最新版本*但菜单栏里还是旧的,是你本地的 tap 副本过期了 ——
Homebrew 不会在每条命令时都重新拉取第三方 tap:

```bash
brew update && brew upgrade --cask --greedy kenshinice-ai/tap/pwe-mac-monitor
```

Cask 会在替换前先退出正在运行的 App,菜单栏应用需要这一步:否则包体会在进程运行时被换掉,
旧版本会一直留在菜单栏里直到下次登录。

直接下的 `.dmg`?先从菜单栏退出,再把新的拖过去。

### 卸载

用 Homebrew 装的，运行 `brew uninstall --zap --cask pwe-mac-monitor`，App 和设置一起删掉。手动卸载：

1. 如果开着「开机启动」，先在羽翼的菜单里关掉。再打开菜单，前面没有勾。
2. 选「退出 PWE Monitor」。羽翼从菜单栏消失。
3. 在「应用程序」里把 PWE Monitor 拖进废纸篓。
4. 如果设置也要删，在「访达」里用「前往 › 前往文件夹…」删掉这三项，有的可能不存在：
   `~/Library/Preferences/au.com.pwe.macmonitor.plist`、`~/Library/Caches/au.com.pwe.macmonitor`、`~/Library/HTTPStorages/au.com.pwe.macmonitor`。

它没有装别的东西：没有辅助程序，没有后台服务，没有内核扩展。

### 校验下载

发布版本用 Developer ID 证书签名并经 Apple 公证,不会出现「无法验证开发者」的提示。
想自己校验的话,在下载目录里执行:

```bash
shasum -a 256 -c SHA256SUMS.txt
```

## 系统要求

macOS 14(Sonoma)或更高,Apple 芯片 Mac(M1 及以后)。

**不支持 Intel Mac,并且不会支持**:功耗和逐核数据来自 Apple 芯片上的性能计数器,
Intel 硬件上不存在这些计数器。

## 命令行

```bash
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --probe        # 人类可读的一次读数
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --json --loop  # 每行一个 JSON,持续输出
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --channels     # 这颗芯片的核心、频率表和功耗计数器叫什么;读数缺失时报障用
```

温度看着不对时，按名字列出最热的 20 个传感器（每行一个，例如 `94.4  SMC  Tp1x`），在让你起疑的负载还在跑时运行：

```bash
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --json | python3 -c 'import json,sys; L=json.load(sys.stdin)["sensor_list"]; [print("%6.1f  %-4s %s" % (s["value"], s["source"], s["name"])) for s in sorted(L, key=lambda s: -s["value"])[:20]]'
```

### 一台我们没见过的 Mac

一条命令收齐报告需要的一切：`--channels` 的计数器清单，45 秒读数里每条功耗、每类核心做了什么、
每个数字从哪来，最后一次完整读数，以及最热的 20 个传感器。运行时让 GPU 干点活（放视频、游戏、渲染），
守着 CLPC 读数的那道核对才有东西可判：

```bash
"/Applications/PWE Monitor.app/Contents/MacOS/pwemon" --report
```

从 1.10 起，设置菜单里的**存一份报告…**做同样的事，并存成文本文件。

输出一屏放得下。在店里的一台 Mac 上（M5 Pro、M6、M5 Ultra，或任何还不在[已测芯片](docs/power-rails.md)里的），一趟就够：

1. 从 [pwestudio.site/macmonitor](https://pwestudio.site/macmonitor) 下载磁盘映像，双击打开。app 留在原处，不用安装，也不用打开。
2. 打开「终端」，直接从磁盘映像运行：
   `"/Volumes/PWE Monitor/PWE Monitor.app/Contents/MacOS/pwemon" --report`。
3. 运行时全屏放一段视频。
4. 结束后给屏幕拍一张照；计数器顶出屏幕的话，往上滚一次再拍。

离开前推出磁盘映像，把下载的文件移到废纸篓。这份报告只读不写，不留偏好设置也不留文件，没有别的要清理。

这些输出是机器接口，固定为英文。

## 从源码构建、内部实现与发布流程

见 [English README](README.md) —— 构建、性能开销、代码结构和发布步骤都在那里,
面向的是会去读源码的人。

## 支持

PWE Monitor 免费，而且会一直免费：没有锁住的功能，app 也从不开口要。如果它在你的菜单栏里派上了
用场，[pwestudio.site/support](https://pwestudio.site/support) 说明了怎么支持我们 —— 所有免费的
PWE 工具共用这一页。最有用的往往是一份来自我们没有的 Mac 的报告：开一个 issue，附上
`pwemon --report` 的输出。

## 授权

MIT。见 [LICENSE](LICENSE) 与 [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)。

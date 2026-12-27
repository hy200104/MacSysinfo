# MacSysinfo

一个常驻 macOS 菜单栏的原生小工具：在状态栏显示所选的实时读数，点开面板即可查看 SoC 温度、充电器输入电流、充电器输入功率、电池输出功率、整机功耗和每个风扇的转速百分比。

- 启动后只有菜单栏图标（温度计 + 当前读数），**没有窗口、没有 Dock 图标**（`LSUIElement`）。
- 只读取系统接口（IOKit 的 `AppleSMC` 用户客户端），不装驱动、不用 root/sudo、无第三方运行时依赖。
- 不记录任何日志或历史；**读数只保存在内存里**，唯一的持久化数据是你在设置里选择的菜单栏显示项（`UserDefaults` 的 `menuBarItems`）。每秒采样一次，始终只保留内存里的当前这一帧读数。
- 界面为中文，仅原生 AppKit + SwiftUI。
- 以 [MIT 许可证](LICENSE) 开源。

## v1.1 更新

- **电池输出功率（W）**：取代 v1.0 的“电池输出电流（A）”。由 `B0AC`（有符号 mA）与 `B0AV`（电池电压 mV）换算，符号取反：**正值 = 电池供电，负值 = 充电（功率流入电池）**，`0.0 W` = 电池当前未输出功率。`B0AC = 0` 时直接记为 `0 W`；读不到 `B0AC` 时回退到 SMC 的 `PPBR` 功率读数。
- **整机功耗（W）**：新增。优先读取 `PSTR`；没有该键时用 `PDTR + PPBR`（充电器输入功率 + 电池功率）估算。
- **菜单栏显示设置**：面板右上角齿轮，或右键菜单 `设置…`（⌘,）打开。可勾选 6 个读数中的任意多个，菜单栏按固定顺序依次显示；默认只显示 SoC 温度，一个都不选时只显示图标；`恢复默认` 一键还原。选择会保存并在下次启动时恢复。
- 面板、图例和脚注同步更新：`电池输出功率` 行带正负号，图例说明供电/充电/未输出状态。

## 预览

真实运行窗口的截图（本机 MacBookPro18,1 / M1 Pro / macOS 15.8.4）：

- 菜单栏（同时勾选 SoC 温度、整机功耗、风扇转速时）：![菜单栏](docs/preview-menubar.png)
- 面板（放大）：![面板](docs/preview-popover.png)
- 菜单栏显示设置：![设置](docs/preview-settings.png)

## 下载 / 安装

从 [Releases](https://github.com/hy200104/MacSysinfo/releases) 下载 `MacSysinfo-1.1.zip`，解压得到 `MacSysinfo.app`，拖进 `/Applications` 即可。

也可以在本机直接构建并安装（要求：macOS 13 及以上、已安装 Xcode Command Line Tools，`xcode-select --install`；不需要 Xcode、SwiftPM 或 Homebrew）：

```bash
./build.sh          # 生成 build/MacSysinfo.app（ad-hoc 签名）
./build.sh test     # 同上，并运行 MonitorCore 单元测试
cp -R build/MacSysinfo.app /Applications/
```

### 退出后下次怎么打开

退出（右键菜单、`⌘Q` 或面板里的 `退出`）之后，应用不会留在后台，也不会自启动，下次按任意一种方式打开即可：

1. **聚焦搜索**：按 `⌘Space`，输入 `MacSysinfo`，回车。
2. **启动台 / 访达**：打开 `/Applications`，双击 `MacSysinfo`。
3. **终端**：`open /Applications/MacSysinfo.app`。

打开后同样没有窗口，只会看到菜单栏多出温度计图标。想开机自动出现在菜单栏，可在「系统设置 → 通用 → 登录项」里点 `+` 添加 `/Applications/MacSysinfo.app`。

> 说明：本项目只有 ad-hoc 签名、没有 Apple 公证。在自己这台 Mac 上从本机构建/`cp` 安装可以直接打开；如果从浏览器下载后首次打开提示“无法验证开发者”，到「系统设置 → 隐私与安全性」点“仍要打开”，或在终端执行 `xattr -dr com.apple.quarantine /Applications/MacSysinfo.app`。

## 使用

- 启动后只出现在菜单栏，没有 Dock 图标、没有主窗口。
- 菜单栏图标是温度计，后面按你勾选的显示项依次显示紧凑读数（默认只有 SoC 温度，例如 `42°`）：
  - `SoC 温度` → `42°`（整数度）
  - `充电器输入电流` → `0.69A`（两位小数）
  - `充电器输入功率` → `26.6W`（一位小数）
  - `电池输出功率` → `0.0W` / `-8.0W`（一位小数，正值供电、负值充电）
  - `整机功耗` → `26.6W`（一位小数）
  - `风扇转速` → `36%`（取转速百分比最高的那个风扇）
  - 传感器不可用时显示 `—`。
- 鼠标悬停在菜单栏图标上会显示 tooltip：各已选项的完整读数和单位（如 `SoC 温度 57.4 °C · 整机功耗 26.6 W · 点击查看详情`）。
- 左键点击图标打开/关闭面板，面板里显示：
  - **SoC 温度**：大字读数（如 `47.7 °C`）和来源传感器说明（`SoC Die Max · TCDX`）。
  - **充电器输入电流**（A）、**充电器输入功率**（W）、**电池输出功率**（W，带正负号）、**整机功耗**（W）。
  - **电池功率状态说明**：`电池正在供电` / `电池正在充电（功率流入）` / `电池当前未输出功率`，右侧提示 `正值供电 · 负值充电`。
  - **风扇转速**：每个风扇的百分比（`实际 RPM / 最高 RPM` 四舍五入到整数百分比，限制在 0–100%），以及进度条。
  - 面板右上角齿轮打开**菜单栏显示设置**；底部有 `退出` 按钮。
- 右键点击图标弹出菜单：`设置…`（⌘,）和 `退出 MacSysinfo`（⌘Q）。
- 设置窗口：
  - 6 个复选项，每行右侧显示该读数的当前预览值（如 `当前 53°`）。
  - 菜单栏始终按固定顺序显示选中的项：SoC 温度 → 充电器输入电流 → 充电器输入功率 → 电池输出功率 → 整机功耗 → 风扇转速，与勾选先后无关。
  - 一个都不选时只显示温度计图标；项目较多时系统可能隐藏部分菜单栏图标。
  - `恢复默认` 还原为只显示 SoC 温度；`完成`（回车）关闭窗口。勾选改动立即生效，无需重启。
- 每秒刷新一次；面板打开时会立刻取一帧最新读数。

### 菜单栏选择的保存

- 只有“菜单栏显示哪些项”会被保存：写入 `UserDefaults` 的 `menuBarItems`（字符串数组，按固定顺序保存所选读数的 id，如 `socTemperature`、`systemTotalPower`、`fanSpeed`），对应 `~/Library/Preferences/com.local.MacSysinfo.plist`。只有该项不存在时使用默认（仅 SoC 温度）；显式清空后保存的是空数组 `()`，启动时即只有图标。
- 未改动过设置时不会写入该键（实测 plist 在首次切换显示项后才出现）。未知的 id 会被忽略；如果一个都无法识别则回退到默认选择。
- 除此之外不写任何偏好设置、日志、历史或缓存文件；温度/功率/风扇读数只存在于内存。

## 传感器与换算

数据来自 AppleSMC（Apple Silicon 机型上的键名），只做读取：

| 显示项 | SMC 键 | 类型 | 换算 / 规则 |
| --- | --- | --- | --- |
| SoC 温度 | `TCDX`，回退 `TCMz`、`TCMb` | `flt`（°C） | 按顺序取第一个有限且在 `(1, 150)` 内的值；`TCDX` 为 SoC Die Max，`TCMz` 为 CPU Die Max，`TCMb` 为 CPU Virtual Die。面板上标注实际使用的键。 |
| 风扇数量 | `FNum` | `ui8` | 上限 16 个；若缺少 `FNum`，从 0 开始探测 `F0Ac/F0Mx` 直到两个键都不存在。 |
| 风扇实际转速 | `F<n>Ac`（n 从 0 起） | `flt`（RPM） | 原值显示，如 `1542 RPM / 4296 RPM`。 |
| 风扇最高转速 | `F<n>Mx` | `flt`（RPM） | 百分比 = `round(clamp(实际 / 最高, 0, 1) × 100)`；实际值缺失、最高值 ≤ 1 或非法时显示 `—` 与 `转速不可用`。菜单栏的“风扇转速”取所有风扇中最高的百分比。 |
| 充电器输入电流 | `ID0R` | `flt`（A） | 保留两位小数，如 `0.50 A`。 |
| 充电器输入功率 | `PDTR` | `flt`（W） | 保留一位小数，如 `14.0 W`。 |
| 电池输出功率 | `B0AC`（mA）+ `B0AV`（mV），回退 `PPBR`（W） | `si16` + `ui16` / `flt` | `B0AC` 正值表示电流流入电池（充电），`B0AV` 为电池电压。`B0AC == 0` 时直接为 `0 W`（电池空闲，不读取 `PPBR`）；否则 `输出功率(W) = -(B0AC / 1000) × (B0AV / 1000)`，显示一位小数并带符号：正值 = 电池供电，负值 = 充电。没有 `B0AC` 或 `B0AV` 无法换算时回退到 `PPBR`。 |
| 整机功耗 | `PSTR`，回退 `PDTR + PPBR` | `flt`（W） | 优先用 `PSTR`（整机消耗功率）；没有该键且 `PDTR` 与 `PPBR` 都有效时用两者之和估算；都不可用显示 `—`。 |

约定与边界：

- 读不到、格式/类型对不上、或数值非有限时一律显示 `—`，编码上的 `-0` 归一化为 `0`，不会出现 `-0.00 A` 或 `-0.0 W`；四舍五入后为零的负数同样显示 `0.0`。
- `B0AC` 用有符号 16 位小端解码；`Int16.min`（-32768 mA）取反后为 `+32.768 A`，不会溢出。
- 在仅接电源且电池已充满的空闲状态下，实测 `B0AC = 0 mA`，面板显示 `0.0 W` 和“电池当前未输出功率”；电池供电/充电时的非零功率由单元测试覆盖（正负号、`B0AC=0` 短路、缺少 `B0AV` 回退 `PPBR`、`Int16.min`），当前硬件上未观察到非零值。
- 本机实测 `PSTR`（约 27–30 W）与 `PDTR + PPBR` 不完全相等（`Phase 0.75×PDTR` 等功耗读数口径不同），因此优先采用 `PSTR`；该键属于 Apple 未公开接口，不同机型可能没有 `PSTR`，此时才回退到 `PDTR + PPBR`。
- 不读取、不展示 `AC-I`/`AC-W`/`ACPW`/`CH*` 或 IOKit 的电源适配器/电池详情，只用上表这些键。

## 构建细节

- `build.sh` 把 C 的 SMC 读取层、`MonitorCore` 库、测试 runner 和 App 全部编进 `build/`，产物是 `build/MacSysinfo.app`（`Contents/MacOS/MacSysinfo`、`Info.plist`、`_CodeSignature`）。
- 本机的 CLT 里有两份互相冲突的 `SwiftBridging` module map（`usr/include/swift/module.modulemap` 与 `bridging.modulemap`），直接调用 `swiftc`/`swift build` 会报重复模块。`build.sh` 把 `usr/include` 拷到 `build/toolchain/usr/include`、删掉旧的 `module.modulemap`，再用 `-resource-dir` 指过去；所有中间文件都留在项目的 `build/` 里。
- `Package.swift` 保留了标准 SwiftPM 结构（`CSMC` / `MonitorCore` / `MacSysinfo` / `MonitorCoreTests`），供有完整 Xcode 或正常 SwiftPM 的环境使用；当前这台只装了 CLT 的机器由 `build.sh` 直接编译。
- 工作区是 fileprovider 同步目录，同步服务可能在几秒内给 `.app` 目录重新贴上 `com.apple.FinderInfo` 等扩展属性，导致在工作区内 `codesign --verify` 偶发报 “resource fork, Finder information, or similar detritus not allowed”。签名本身有效（CDHash 可在 `codesign -dvvv` 中核对）。用 `ditto --norsrc --noextattr` 拷到 `/tmp` 或 `/Applications` 后，`codesign --verify --deep --strict` 通过（`valid on disk` / `satisfies its Designated Requirement`）。`build.sh` 会重试校验，仍被同步服务干扰时只打印提示、不中断构建。

## 项目结构

```
Sources/CSMC/            只读 AppleSMC 用户客户端（C）与 smc.h / module.modulemap
Sources/MonitorCore/     SMCReading 协议、AppleSMCReader、SensorSnapshot、SensorSampler、SensorFormat、MenuBarSettings
Sources/MacSysinfo/      AppDelegate（状态栏项、定时器、弹窗、右键菜单、设置窗口）、MonitorView、SettingsView、MonitorModel、main
Tests/MonitorCoreTests/  独立断言测试（不依赖 XCTest）：149 项，覆盖百分比取整、符号处理、回退顺序、功率换算、菜单栏设置编解码、格式化等
Resources/Info.plist     LSUIElement 等应用配置（版本 1.1）
docs/                    菜单栏、面板与设置窗口的实机截图
tools/smcprobe.c         只读诊断工具：打印 SMC 键原始值与解码值（make 目标外的可选诊断，不参与应用运行）
build.sh                 构建、测试、组装并 ad-hoc 签名 .app
LICENSE                  MIT
```

## 验证记录与限制

- `./build.sh test`：`149 checks, 0 failures`，无编译警告。
- `codesign --verify --deep --strict`：安装后的 `/Applications/MacSysinfo.app` 通过；`otool -L` 只列出系统库/框架（AppKit、SwiftUI、Combine、Foundation、CoreFoundation、CoreGraphics、IOKit 及 Swift 运行时）。无第三方依赖。
- 实机（MacBookPro18,1 / M1 Pro / macOS 15.8.4）：
  - 菜单栏默认显示温度计 + 整数温度（如 `51°`），与同一时刻 `smcprobe` 的 `TCDX` 一致；宽度随所选读数增减，勾选顺序不影响显示顺序（固定为 SoC 温度 → 充电器输入电流 → 充电器输入功率 → 电池输出功率 → 整机功耗 → 风扇转速）。
  - 面板显示实时温度（如 `50.5 °C`）、`充电器输入电流 0.81 A`、`充电器输入功率 22.5 W`、`电池输出功率 0.0 W`、`整机功耗 21.2 W`、两个风扇的 RPM/百分比，数值与同一时刻 `smcprobe`（`TCDX`、`ID0R`、`PDTR`、`PSTR`、`PPBR`、`B0AC`、`B0AV`、`F0Ac/F0Mx`、`F1Ac/F1Mx`）同量级并每秒刷新。
  - 设置窗口：勾选/取消立即更新菜单栏，右侧预览值与实时读数一致；`恢复默认` 还原为仅 SoC 温度（按钮随之为禁用态）；`完成`（及关闭按钮）关闭窗口，再次从齿轮或右键 `设置…` 打开时保留原选择。
  - 持久化：`defaults read com.local.MacSysinfo` 只出现 `menuBarItems` 一个键（选择多个时如 `(socTemperature, chargerInputCurrent, systemTotalPower, fanSpeed)`，全不选时为 `()`）；退出并重新 `open -a /Applications/MacSysinfo.app` 后菜单栏显示与设置窗口勾选状态一致。
  - 右键菜单含 `设置…`（⌘,）和 `退出 MacSysinfo`（⌘Q）；tooltip 显示各已选项的完整读数（通过辅助功能树核对 `help` 文本）。
  - 截图通过窗口抓取获得（`docs/preview-menubar.png` 为菜单栏区域实拍，`docs/preview-popover.png` 与 `docs/preview-settings.png` 为窗口截图）。
- 这些 SMC 键属于 Apple 未公开接口，不同机型/系统版本上键名或可用性可能不同；缺失时界面会显示 `—`。未在除上述机型外的机器上测试；电池非零充放功率与 `PSTR` 缺失回退路径仅由单元测试覆盖。

## 许可证

[MIT](LICENSE) © 2026 hy200104

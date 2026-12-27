# MacSysinfo

一个常驻 macOS 菜单栏的原生小工具：在状态栏显示 SoC 温度，点开面板即可查看实时温度、充电器输入电流、充电器输入功率、电池输出电流和每个风扇的转速百分比。

- 启动后只有菜单栏图标（温度计 + 当前温度），**没有窗口、没有 Dock 图标**（`LSUIElement`）。
- 只读取系统接口（IOKit 的 `AppleSMC` 用户客户端），不装驱动、不用 root/sudo、无第三方运行时依赖。
- 不记录任何日志、历史或持久化数据：不写文件、不写偏好设置、不写 os_log/NSLog，也不产生 App Support / Caches / Containers 目录下的状态文件。每秒采样一次，只保留内存里的当前这一帧读数。
- 界面为中文，仅原生 AppKit + SwiftUI。
- 以 [MIT 许可证](LICENSE) 开源。

## 预览

真实运行窗口的截图（本机 M1 Pro / macOS 15.8）：

- 菜单栏图标与展开后的面板：![菜单栏与面板](docs/preview-menubar.png)
- 面板（放大）：![面板](docs/preview-popover.png)

## 下载 / 安装

从 [Releases](https://github.com/hy200104/MacSysinfo/releases) 下载 `MacSysinfo-1.0.zip`，解压得到 `MacSysinfo.app`，拖进 `/Applications` 即可。

也可以在本机直接构建并安装（要求：macOS 13 及以上、已安装 Xcode Command Line Tools，`xcode-select --install`；不需要 Xcode、SwiftPM 或 Homebrew）：

```bash
./build.sh          # 生成 build/MacSysinfo.app（ad-hoc 签名）
./build.sh test     # 同上，并运行 MonitorCore 单元测试
cp -R build/MacSysinfo.app /Applications/
```

### 退出后下次怎么打开

退出（右键菜单或面板里的 `退出`）之后，应用不会留在后台，也不会自启动，下次按任意一种方式打开即可：

1. **聚焦搜索**：按 `⌘Space`，输入 `MacSysinfo`，回车。
2. **启动台 / 访达**：打开 `/Applications`，双击 `MacSysinfo`。
3. **终端**：`open /Applications/MacSysinfo.app`。

打开后同样没有窗口，只会看到菜单栏多出温度计图标。想开机自动出现在菜单栏，可在「系统设置 → 通用 → 登录项」里点 `+` 添加 `/Applications/MacSysinfo.app`。

> 说明：本项目只有 ad-hoc 签名、没有 Apple 公证。在自己这台 Mac 上从本机构建/`cp` 安装可以直接打开；如果从浏览器下载后首次打开提示“无法验证开发者”，到「系统设置 → 隐私与安全性」点“仍要打开”，或在终端执行 `xattr -dr com.apple.quarantine /Applications/MacSysinfo.app`。

## 构建细节

- `build.sh` 把 C 的 SMC 读取层、`MonitorCore` 库、测试 runner 和 App 全部编进 `build/`，产物是 `build/MacSysinfo.app`（`Contents/MacOS/MacSysinfo`、`Info.plist`、`_CodeSignature`）。
- 本机的 CLT 里有两份互相冲突的 `SwiftBridging` module map（`usr/include/swift/module.modulemap` 与 `bridging.modulemap`），直接调用 `swiftc`/`swift build` 会报重复模块。`build.sh` 把 `usr/include` 拷到 `build/toolchain/usr/include`、删掉旧的 `module.modulemap`，再用 `-resource-dir` 指过去；所有中间文件都留在项目的 `build/` 里。
- `Package.swift` 保留了标准 SwiftPM 结构（`CSMC` / `MonitorCore` / `MacSysinfo` / `MonitorCoreTests`），供有完整 Xcode 或正常 SwiftPM 的环境使用；当前这台只装了 CLT 的机器由 `build.sh` 直接编译。
- 工作区是 fileprovider 同步目录，同步服务可能在几秒内给 `.app` 目录重新贴上 `com.apple.FinderInfo` 等扩展属性，导致在工作区内 `codesign --verify` 偶发报 “resource fork, Finder information, or similar detritus not allowed”。签名本身有效（CDHash 可在 `codesign -dvvv` 中核对）。用 `ditto --norsrc --noextattr` 拷到 `/tmp` 或 `/Applications` 后，`codesign --verify --deep --strict` 通过（`valid on disk` / `satisfies its Designated Requirement`）。`build.sh` 会重试校验，仍被同步服务干扰时只打印提示、不中断构建。

## 使用

- 启动后只出现在菜单栏，没有 Dock 图标、没有主窗口。
- 菜单栏显示温度计图标和整数温度，例如 `42°`；传感器不可用时显示 `—`。
- 左键点击图标打开/关闭面板，面板里显示：
  - **SoC 温度**：大字读数（如 `47.7 °C`）和来源传感器说明（`SoC Die Max · TCDX`）。
  - **充电器输入电流**（A）、**充电器输入功率**（W）。
  - **电池输出电流**（A，带符号）及状态说明：`电池正在放电` / `电池正在充电（电流流入）` / `当前无充放电流`。
  - **风扇转速**：每个风扇的百分比（`实际 RPM / 最高 RPM` 四舍五入到整数百分比，限制在 0–100%），以及进度条。
- 右键点击图标弹出菜单，可 `退出 MacSysinfo`（⌘Q）；面板底部也有 `退出` 按钮。
- 每秒刷新一次；面板打开时也会立刻取一帧最新读数。

## 传感器与换算

数据来自 AppleSMC（Apple Silicon 机型上的键名），只做读取：

| 显示项 | SMC 键 | 类型 | 换算 / 规则 |
| --- | --- | --- | --- |
| SoC 温度 | `TCDX`，回退 `TCMz`、`TCMb` | `flt`（°C） | 按顺序取第一个有限且在 `(1, 150)` 内的值；`TCDX` 为 SoC Die Max，`TCMz` 为 CPU Die Max，`TCMb` 为 CPU Virtual Die。面板上标注实际使用的键。 |
| 风扇数量 | `FNum` | `ui8` | 上限 16 个；若缺少 `FNum`，从 0 开始探测 `F0Ac/F0Mx` 直到两个键都不存在。 |
| 风扇实际转速 | `F<n>Ac`（n 从 0 起） | `flt`（RPM） | 原值显示，如 `0 RPM / 4296 RPM`。 |
| 风扇最高转速 | `F<n>Mx` | `flt`（RPM） | 百分比 = `round(clamp(实际 / 最高, 0, 1) × 100)`；实际值缺失、最高值 ≤ 1 或非法时显示 `—` 与 `转速不可用`。 |
| 充电器输入电流 | `ID0R` | `flt`（A） | 保留两位小数，如 `0.50 A`。 |
| 充电器输入功率 | `PDTR` | `flt`（W） | 保留一位小数，如 `14.0 W`。 |
| 电池输出电流 | `B0AC` | `si16`（mA） | `B0AC` 正值表示电流流入电池（充电）。界面显示的是“电池输出电流”，符号取反：`输出(A) = -B0AC / 1000`。正值 = 放电，负值 = 充电，0 = 无充放电流；`0.00 A` 不显示正号。 |

约定与边界：

- 读不到、格式/类型对不上、或数值非有限时一律显示 `—`，编码上的 `-0` 归一化为 `0`，不会出现 `-0.00 A`。
- `B0AC` 用有符号 16 位小端解码；`Int16.min`（-32768 mA）取反后为 `+32.768 A`，不会溢出。
- 在仅接电源且电池已充满的空闲状态下，实测 `B0AC = 0 mA`，面板显示 `0.00 A` 和“当前无充放电流”；电池放电/充电时的非零读数由单元测试覆盖，但当前硬件上未观察到非零值。
- 不读取、不展示 `AC-I`/`AC-W`/`ACPW`/`CH*` 或 IOKit 的电源适配器/电池详情，只用上表这些键。

## 无日志 / 无持久化

- 代码里没有 `NSLog`、`os_log`/`Logger`、`print`、文件写入、`UserDefaults`、数据库、plist 或序列化调用；`SensorSnapshot` 只存在于内存。
- 运行中的进程只打开了可执行文件、系统框架/库和 `/dev/null`，没有可写文件描述符；不会生成 `~/Library/Preferences/com.local.MacSysinfo.plist`、`Application Support`、`Caches`、`Containers` 或 `Saved Application State` 下的任何条目。
- 唯一的“缓存”是 C 读取层内存里最多 32 条的 SMC 键类型信息，不落盘，进程退出即消失。

## 项目结构

```
Sources/CSMC/            只读 AppleSMC 用户客户端（C）与 smc.h / module.modulemap
Sources/MonitorCore/     SMCReading 协议、AppleSMCReader、SensorSnapshot、SensorSampler、SensorFormat
Sources/MacSysinfo/      AppDelegate（状态栏项、定时器、弹窗、右键菜单）、MonitorView、MonitorModel、main
Tests/MonitorCoreTests/  独立断言测试（不依赖 XCTest）：77 项，覆盖百分比取整、符号处理、回退顺序、格式化等
Resources/Info.plist     LSUIElement 等应用配置
tools/smcprobe.c         只读诊断工具：打印 SMC 键原始值与解码值（make 目标外的可选诊断，不参与应用运行）
build.sh                 构建、测试、组装并 ad-hoc 签名 .app
LICENSE                  MIT
```

## 验证记录与限制

- `./build.sh test`：`77 checks, 0 failures`，无编译警告。
- `codesign --verify --deep --strict`：安装后的 `/Applications/MacSysinfo.app` 通过；`otool -L` 只列出系统库/框架（AppKit、SwiftUI、Combine、Foundation、CoreFoundation、CoreGraphics、IOKit 及 Swift 运行时）。无第三方依赖。
- 实机（MacBookPro18,1 / M1 Pro / macOS 15.8.4）：菜单栏项窗口存在（WindowServer layer 25，标题 `Item-0`），截取的菜单栏片段显示温度计图标与实时温度（如 `44°`、`41°`、`43°`），与同一时刻 `tools/smcprobe` 的 `TCDX` 读数一致；`lsof` 确认无日志/状态文件。
- 面板在真实桌面上通过 `screencapture -l <window>` 截取（见 `docs/`）：标题为 `MacSysinfo`，显示实时温度（如 `57.4 °C`）、电流、功率、电池状态、两个风扇的转速百分比与“退出”按钮；同一时刻 `smcprobe` 读数 `TCDX=57.653`、`ID0R=0.884`、`PDTR=24.682`，面板读数与之同量级并每秒刷新。此前在锁屏状态下还做过离屏渲染，浅色/深色外观下布局、中文字体和数值均正常。
- 这些 SMC 键属于 Apple 未公开接口，不同机型/系统版本上键名或可用性可能不同；缺失时界面会显示 `—`。未在除上述机型外的机器上测试。

## 许可证

[MIT](LICENSE) © 2026 hy200104

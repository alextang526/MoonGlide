# MoonGlide

[English](#english) · [简体中文](#简体中文)

## English

MoonGlide is a lightweight macOS menu bar app for external displays, smooth mouse scrolling and sleep controls. It uses native AppKit and runs as a single process.

**Version 2.2.3** · Apple silicon · macOS 14 or later · English and Simplified Chinese

**[Personal and noncommercial license](LICENSE)** · Free for personal use at home and at work. [Commercial licensing](#commercial-licensing)

### First use

1. Build MoonGlide using the steps below. Copy `MoonGlide.app` to Applications and open it.
2. **Right-click the moon** in the menu bar to open the menu on that display. **Left-clicking puts your Mac to sleep immediately by default.**
3. Open **Settings → General** to change the left-click action, enable launch at login or review permissions.

MoonGlide follows your macOS language preferences. To [use a different language just for MoonGlide](https://support.apple.com/guide/mac-help/mh26684/mac), select it under **System Settings → General → Language & Region → Applications**, then quit and reopen the app.

Global mouse and media key handling requires Accessibility access. The name of this permission varies by macOS version. Use the button in **General** to open the relevant settings. Display sliders and sleep actions work without this permission.

### Privacy

MoonGlide uses a macOS event tap to handle wheel input and recognize brightness and media keys. Other keystrokes pass through. The app does not log typed text, send input events over the network or include analytics. Settings are stored locally. The website and support pages open in your browser only when you click their buttons.

### Controls

| Setting | What it does |
| --- | --- |
| **General** | Choose **Sleep Mac** or **Turn Off Displays Only** for left-click. Both actions remain available on right-click. |
| **Displays** | Adjust brightness independently. Brightness keys follow the pointer. Magic Keyboard brightness keys and F14/F15 are supported. Regular F1/F2 are unaffected. |
| **Mouse** | Adjust scroll speed, smoothing and minimum step. Try the wheel over the ruler. **Restore Defaults** resets only mouse settings to 3×, 72 ms, 32 px, smoothing on and vertical scrolling reversed. |
| **Power** | Check the system display sleep timer, set the battery time limit and control speaker switching. |
| **About** | Check the version, visit the [website](https://alextang526.github.io/MoonGlide-Site/) or [support page](https://alextang526.github.io/MoonGlide-Site/support/), or read the app license and third-party notices. |

Scrolling adapts to the refresh rate of the display under the pointer. Moving the pointer away from where you scrolled stops the remaining wheel motion, so it won’t carry over to another pane or display. Trackpad gestures and continuous scroll events pass through. If Mos or MonitorControl is running, MoonGlide leaves scrolling or media keys to that app respectively.

### Display sleep and audio

**Turn Off Displays Only** puts the displays to sleep while keeping the Mac awake during inactivity. On AC power there is no time limit. On battery, choose 15 minutes, 30 minutes (default), 1 hour or no limit. Plugging in cancels the timer. Unplugging starts a new timer. When it expires, normal sleep rules resume. Waking the displays or quitting MoonGlide ends the session. Closing a laptop lid or running low on battery can still put the Mac to sleep.

Volume keys work when a single **LG ULTRAFINE** is the default audio output. Mute sets the volume to zero and restores the previous level when unmuted. If speaker switching is enabled, MoonGlide routes LG audio to the built-in speakers before display sleep and restores only the routes it changed after wake. It waits up to 15 seconds for the LG to reconnect.

For automatic display sleep, MoonGlide estimates the handoff time from the system timer and idle time. It tries to switch about five seconds before sleep and cancels if activity resumes or sleep is blocked. If macOS delays sleep, the handoff may be missed. Use **Detect Displays** to refresh levels after adjusting a monitor directly.

### Build and test

Use Xcode with a macOS 14 or newer SDK. Run these commands from the repository root in a logged-in macOS desktop session with a display. The tests use AppKit and display refresh callbacks.

```sh
dir="$(mktemp -d "${TMPDIR%/}/MoonGlide.XXXXXXXX")"
export TMPDIR="$dir/"
./test.sh "$dir"
./build.sh "$dir/build"
open -R "$dir/build/MoonGlide.app"
```

The default build uses ad hoc signing. To sign with a locally installed certificate, run `SIGN_ID="Apple Development" ./build.sh "$dir/build"`. Changing the signing identity may require granting access again. The test suite runs in both languages and simulates sleep commands, audio routing, login registration and display writes.

### Compatibility

Tested on an M4 Mac mini with an LG ULTRAFINE and a P27QBB-RA. MacBook battery transitions were simulated. Monitor support depends on DDC/CI, the connection and the macOS version. MoonGlide uses private IOAVService interfaces on Apple silicon.

### Commercial licensing

MoonGlide is source-available under the [MoonGlide Personal and Noncommercial License 1.0](LICENSE). The license includes English and Simplified Chinese text. The Chinese text controls if they differ.

| Use | Permission |
| --- | --- |
| Install and use it yourself, including ordinary work on an employer-provided Mac | Free |
| Study, build or modify it for personal or noncommercial use | Free |
| Share original or modified copies for free for noncommercial purposes | Keep the license and notices, identify changes and follow the [terms](LICENSE) |
| Deploy it centrally for a business, including via device management | Prior written permission required |
| Sell, resell, charge for distribution or bundle it into a commercial product or service | Prior written permission required |

Contact [@alextang526](https://github.com/alextang526) to request commercial terms. If you have repository access, [open a licensing inquiry](https://github.com/alextang526/MoonGlide/issues/new?title=Commercial%20licensing) with a brief description of your use and deployment size. Keep confidential details out of public issues. Fees are agreed separately. A request does not grant permission.

The license applies to the MoonGlide materials supplied with it. Earlier grants remain unaffected. Apple system symbols and the legacy menu bar PNG are excluded.

### Third-party credits

The scrolling implementation was written independently. DDC packet handling was adapted from [MonitorControl](https://github.com/MonitorControl/MonitorControl) under its [MIT license](MonitorControl-LICENSE.txt).

---

## 简体中文

MoonGlide 是一款轻量的 macOS 菜单栏工具，可以调节外接显示器、平滑鼠标滚动，也可以控制电脑休眠和息屏。应用采用原生 AppKit，只有一个常驻进程。

**版本 2.2.3** · Apple 芯片 · macOS 14 或更高版本 · 支持英文与简体中文

**[个人与非商业使用许可](LICENSE)** · 个人自用、日常办公免费。[商业授权说明](#商业授权)

### 第一次使用

1. 按下方步骤构建，将 `MoonGlide.app` 复制到「应用程序」并打开。
2. **右键单击菜单栏的月亮**，菜单会在当前屏幕弹出。**默认左键单击会让电脑立即休眠。**
3. 打开「设置 → 通用」，可以更改左键操作、开启登录时自动启动，或查看权限状态。

MoonGlide 默认跟随 macOS 的语言偏好。若想[单独切换语言](https://support.apple.com/zh-cn/guide/mac-help/mh26684/mac)，请在「系统设置 → 通用 → 语言与地区 → 应用程序」里为 MoonGlide 选择语言，然后退出并重新打开应用。

全局滚轮和媒体键控制需要辅助功能权限。不同版本的 macOS 对这项权限的命名有所不同，本机测试的 macOS 27.3 将它列在「系统与 App 保护覆盖」中。可以从「通用」页面前往系统设置。未授权时仍能使用显示器滑块和电源操作。

### 隐私

MoonGlide 通过 macOS 事件监听处理滚轮并识别亮度键和媒体键。其他按键直接放行。应用不记录输入的文字，不通过网络发送输入事件，也没有集成统计服务。设置保存在本机。只有点击「项目主页」或「支持作者」时才会在浏览器中打开相应网页。

### 设置

| 页面 | 功能 |
| --- | --- |
| **通用** | 左键可选「电脑休眠」或「息屏并保持运行」。右键菜单始终保留这两项操作。 |
| **显示器** | 独立调节每台外接显示器的亮度。亮度键作用于指针所在屏幕，兼容 Magic Keyboard 亮度键和 F14、F15，不影响普通 F1、F2。 |
| **鼠标** | 调整速度、平滑时间和最小步长，可在下方刻度区试滚。「恢复默认值」只重置鼠标设置，恢复为 3×、72 ms、32 px，并开启平滑滚动和垂直反向。 |
| **电源** | 查看系统自动息屏时间、设置电池供电时限、控制扬声器自动切换。 |
| **关于** | 查看版本、打开[项目主页](https://alextang526.github.io/MoonGlide-Site/)和[赞助页面](https://alextang526.github.io/MoonGlide-Site/support/)或阅读应用使用许可及第三方声明。 |

滚动会适配指针所在屏幕的刷新率。指针明显移开或跨屏时，剩余滚动会停止，避免带动其他区域。触控板手势和连续滚动事件直接放行。如果 Mos 或 MonitorControl 正在运行，MoonGlide 会分别让出滚轮或媒体键控制。

### 息屏与音频

「息屏并保持运行」会关闭显示器并暂时阻止因闲置而休眠。接电时不限时，使用电池时可选 15 分钟、30 分钟（默认）、1 小时或不限制。接回电源会取消计时，再次拔电时重新计时。到期后恢复系统休眠规则，不强制休眠。唤醒屏幕或退出应用会结束保持运行。合盖或电量过低仍可能让笔记本休眠。

只有在唯一匹配的 **LG ULTRAFINE** 是默认音频输出时，音量键才接管该显示器。静音键会将音量调到零，再次按下恢复原音量。开启扬声器切换后，MoonGlide 会在息屏前将 LG 的音频转至内置扬声器，唤醒后只恢复之前切换过的输出，最多等待 15 秒让 LG 重新连接。

自动息屏时，MoonGlide 根据系统设置和闲置时长估算时机，尝试提前约 5 秒切换音频。如果用户恢复操作或有应用阻止息屏，就会取消切换。系统延迟息屏时可能错过切换时机。直接用显示器按键调节后，可点击「重新检测」刷新读数。

### 构建与测试

使用提供 macOS 14 或更新版本 SDK 的 Xcode。测试依赖 AppKit 和显示器刷新回调，请登录有显示器的 macOS 桌面，在仓库根目录执行以下命令。

```sh
dir="$(mktemp -d "${TMPDIR%/}/MoonGlide.XXXXXXXX")"
export TMPDIR="$dir/"
./test.sh "$dir"
./build.sh "$dir/build"
open -R "$dir/build/MoonGlide.app"
```

默认使用临时签名。本机已有开发证书时，可运行 `SIGN_ID="Apple Development" ./build.sh "$dir/build"` 签名。更换签名身份后可能需要重新授权。测试分别在英文和简体中文环境下执行，休眠指令、音频切换、登录项注册和显示器写入均使用模拟操作。

### 兼容性

已在 M4 Mac mini、LG ULTRAFINE 和 P27QBB-RA 双屏环境下测试。MacBook 的电池供电切换只做过模拟测试。外接显示器控制依赖 DDC/CI 和 Apple 芯片平台的 IOAVService 非公开接口，实际兼容性取决于显示器、连接方式和系统版本。

### 商业授权

MoonGlide 提供源码，采用 [MoonGlide 个人与非商业使用许可协议 1.0](LICENSE)。协议提供英文和简体中文文本，如有不一致，以简体中文为准。

| 使用场景 | 授权条件 |
| --- | --- |
| 个人自行安装使用，包括在公司提供的 Mac 上日常办公 | 免费 |
| 为个人自用或非商业目的学习、编译、修改 | 免费 |
| 非商业性免费分享原版或修改版 | 按[协议](LICENSE)保留许可及声明，注明修改内容 |
| 企业统一部署，包括通过设备管理系统安装 | 须事先取得书面授权 |
| 销售、转售、收费分发，或集成、捆绑到商业产品或服务中 | 须事先取得书面授权 |

商业授权请联系 [@alextang526](https://github.com/alextang526)。如能访问仓库，可[提交授权咨询](https://github.com/alextang526/MoonGlide/issues/new?title=Commercial%20licensing)，简述用途与部署规模。请勿在公开 Issue 中填写保密信息。费用另行约定，提交申请本身不构成授权。

许可适用于随附本协议的 MoonGlide 自有内容，既有授权不受影响。Apple 系统符号与历史版本的菜单栏 PNG 图标不在授权范围内。

### 第三方声明

滚轮平滑算法独立实现。DDC 数据包处理改编自 [MonitorControl](https://github.com/MonitorControl/MonitorControl)，随附 [MIT 许可声明](MonitorControl-LICENSE.txt)。

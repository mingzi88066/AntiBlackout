# AntiBlackout

> iOS 17 越狱设备接 HDMI / 拓展坞后，打开 **美团**、**MelonX** 等 App 屏幕黑屏（无画面）的修复插件。

## 为什么会黑屏

这不是线材或拓展坞坏了，而是 **App 主动屏蔽** 了画面输出。iOS 设备通过 USB‑C 拓展坞输出 HDMI 时，系统会向进程报告“存在第二块显示器 / 正在被镜像捕获”。很多 App（支付类、音视频类、金融类）拿到这个信号后，会进入**安全/版权保护模式**：直接铺一层黑色遮罩，阻止被录制或外接大屏播放。

对照你的现象就很清楚：

| 连接方式 | 系统行为 | App 反应 |
| --- | --- | --- |
| MiraScreen 无线投屏器 | 走 AirPlay / Miracast 镜像，系统不创建独立显示器 | 检测不到“外接屏”，正常显示 |
| USB‑C 拓展坞 + HDMI | 系统报告外接显示 / 显示链路被捕获 | 触发保护，整屏黑 |

第二类黑屏通常由下面几个 API 之一触发：

- `UIScreen.screens`（数组里多了一块屏）
- `UIScreen.isCaptured` / `UIScreenCapturedDidChangeNotification`
- `UIScreenDidConnectNotification`（外接屏插入通知）
- `RPScreenRecorder.isRecording`（录屏状态）
- 私有：`_isCaptured`、`isMirrored`、`FBSDisplayIdentity.isExternal`

## 插件做了什么

AntiBlackout 在**所有 App 进程**内把这些信号统一压成“只有一块屏、没有被捕获”：

1. `+[UIScreen screens]` 永远只返回主屏；
2. `isCaptured` / `_isCaptured` / `isMirrored` / `isExternal` 一律返回 `NO`；
3. 拦截 `UIScreenDidConnect/DidDisconnect/ModeDidChange/CapturedDidChange` 四类通知的注册（selector 和 block 两种写法都拦）；
4. `RPScreenRecorder.isRecording` 永远 `NO`；
5. `FBSDisplayIdentity` 的外接/远程判定一律 `NO`。

插件只读判断、不修改渲染管线，所以对系统本身没有副作用；某个 App 不生效时也不会影响其它 App。


## MeloNX 双黑的源码级原因（2026-04 版本）

MeloNX 用 `Common/AirPlay/Air.swift` 接管外接屏，流程是：

1. 监听 `UIScreen.didConnectNotification`，收到后**无条件** `self.connected = true`；
2. 调 `add(screen:)` → `findWindowScene(for:)`，在 `UIApplication.shared.connectedScenes`
   里找 `windowScene.screen == 外接屏` 的场景；
3. 找不到就只重试一次，仍失败则 `completion(nil)`，外接屏窗口从未显示。

而它的 `Info.plist` 里 `UIApplicationSceneManifest` 只有：

```xml
<key>UIApplicationSupportsMultipleScenes</key>
<false/>
```

**没有声明 `UIWindowSceneSessionRoleExternalDisplayNonInteractive`**，系统因此永远不会为它创建
外接屏的 `UIWindowScene`，第 2 步必然失败。

再看 `EmulationView.swift`：

```swift
MetalViewContainer(showView: isConnected ? airplay : true, ...)
```

主屏这一路 `airplay == false`，`connected` 一旦为 true，`showView` 就是 false，
`MetalViewRepresentable.makeUIView` 返回一个没接 Ryujinx 的裸 `MetalView()`。

结果：**主屏视图被隐藏 + 外接屏没有窗口 = 手机和大屏一起黑**。
这是 App 自身的逻辑缺陷，与 iOS 17.0.2 的版本无关；换 17.1.1 也不会好，除非 App 改了
Info.plist 或 Air 的失败处理。

AirPlay / MiraScreen 不产生 `UIScreen`，不触发 `didConnect`，所以那条路正常。

## 三种解法

| 方案 | 效果 | 代价 |
| --- | --- | --- |
| 本插件（拦截通知，保持 connected=false） | 手机正常渲染，大屏镜像手机画面 | 不是 16:9 全屏，有信箱黑边 |
| 给 IPA 的 Info.plist 补 external display role 并重签 | 有机会让 Air 真正拿到 scene，大屏全屏 | 需要 IPA、重签、参数要试 |
| 等 App 作者修 Air 的失败处理 | 原生全屏 | 不可控 |

## 结论更新（2026-12-07，重要）

拉了官方源码逐版本比对后，**真正的问题是 MeloNX 版本，不是 iOS 17.0.2**：

- **MeloNX 2.5 及更早**：`Info.plist` 只有 `UIApplicationSupportsMultipleScenes = false`，
  `Air.swift` 监听 `UIScreen.didConnectNotification`，一旦有外接屏就把 `connected` 置 true，
  但因为没有外接屏 scene，`findWindowScene` 必然失败 → 主屏视图被隐藏 + 外接屏无窗口 = 双黑。
- **MeloNX 2.6**：`Air.swift` 改为监听 `UIScene.didActivateNotification`，Info.plist 里
  `UIApplicationSupportsMultipleScenes` 改成 `true`。
- **MeloNX 2.7**：Info.plist 加了完整的 `UISceneConfigurations`，包含
  `UIWindowSceneSessionRoleExternalDisplay` 和 `...ExternalDisplayNonInteractive`，
  并指定 `ExternalDisplaySceneDelegate`。外接屏终于有了自己的 scene。

**所以最直接的解决是升级 MeloNX 到 2.6/2.7**（最低 iOS 15，兼容你的 17.0.2）。
官方 IPA 在 https://git.ryujinx.app/projects/MeloNX/releases 。

本插件作为兜底：适合暂时不想升级、或升级后美团那类 App 仍因外接屏检测黑屏的情况。
它能让旧版 MeloNX 不进入"双黑"逻辑（退化为镜像），但不能带来 16:9 全屏专属画面。

## 安装

产物是 **rootless deb**（`iphoneos-arm64`），适用于 Dopamine / palera1n rootless / roothide 环境：

1. 用 Sileo / Zebra 打开 `com.mingzi.antiblackout_1.0.0_iphoneos-arm64.deb`，安装；
2. 安装后自动 respring（或手动注销）；
3. 插上拓展坞 HDMI，再打开美团 / MelonX 验证。

卸载：Sileo 里移除 AntiBlackout 即可。

## 只对指定 App 生效（可选）

默认 `Filter = Mode: Any`，注入所有进程，兼容性最好。如果只想让它作用于美团 / MelonX，改
`AntiBlackout.plist`：

```xml
{
    Filter = {
        Bundles = (
            com.meituan.imeituan,
            com.melonx.app
        );
    };
}
```

> Bundle ID 用 Filza 在 `/var/containers/Bundle/Application/.../xxx.app/Info.plist` 里查。

## 验证是否生效

装好并 respring 后，用 Mac 的 **Console.app**（或手机上 `idevicesyslog`）过滤关键字
`AntiBlackout`，再打开美团：

- 看到 `[AntiBlackout] loaded (pid xxxx)` → 注入成功；
- 看到 `[AntiBlackout] blocked observer for UIScreenDidConnectNotification` → 正在拦截；
- 什么都没有 → 插件没加载（检查越狱环境是否 rootless、dylib 是否在
  `/var/jb/Library/MobileSubstrate/DynamicLibraries/`）。

## 编译

本地（macOS + Theos）：

```bash
export THEOS=~/theos
make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

云端：推送到 `main` 分支会自动触发 GitHub Actions（macOS runner），产物在
`Actions -> Build AntiBlackout -> Artifacts`，同时发布到 Releases。

## 如果仍然黑屏

说明黑屏来自**硬件链路的 HDCP 加密**，而不是 App 的软件检测：部分拓展坞的 HDCP 握手不通过，受保护画面（DRM 视频、支付安全界面）在系统层就被切断，任何用户态 hook 都无法恢复。这种情况换一个支持 HDCP 2.x 的拓展坞（或直连带 HDCP 的显示器）即可，插件帮不上忙。

判断方法：黑屏时手机自身屏幕是否正常显示内容。

- 手机正常、只有大屏黑 → 多为 HDCP，硬件层问题；
- 手机和大屏一起黑 / App 界面变黑 → 软件检测，本插件可解。

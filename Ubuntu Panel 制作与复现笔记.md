# Ubuntu Panel 1.2 · 从 Beszel 到 Mac 桌面的制作与复现笔记

**这是一份可以重新生成工程的源码快照。** 想在另一台 Mac 上直接用，请读「使用与换机指南」。想重做或修改面板，请从「从这份笔记还原工程」开始。附录中的 Swift、资源和构建脚本共同生成仪表盘、菜单栏、桌面实时卡片与可独立选设备的系统小组件。

记录日期为 2026-12-09。对应应用版本 1.2，构建号 4，最低 macOS 14.0。本次复现环境为 Apple 芯片 Mac、macOS 15.8.1、Swift 6.1.2、macOS SDK 15.5。构建脚本使用 Swift 5 语言模式，输出 arm64 与 x86_64 通用二进制。Intel 架构可通过产物检查验证；实机运行记录来自 Apple 芯片 Mac。

**导入 NotebookLM。** 在笔记本中添加来源，选择“上传文件”，上传这份原始 Markdown。今后可以问：“为什么 30 秒刷新要做两种桌面视图？”“同一个 Hub 的三台设备怎样各占一张卡？”“哪几处代码决定 60% 的颜色？” 需要精确重建时，在本地对原始 Markdown 运行还原命令，可逐文件核对 SHA-256。[Google 支持的来源格式](https://support.google.com/notebooklm/answer/16215270?hl=zh-Hans)

**本次复现结果**　从本 Markdown 提取的 26 个文件均与原文件逐字节一致。还原工程通过接口、设备绑定及配色测试，成功渲染卡片预览。重新制作的换机包经解压后，主应用和两个扩展均包含双架构，整包通过本机签名校验，随包使用指南与原文一致。接口测试使用模拟 Hub；此次重建验证没有登录真实 Hub。

## 设计从三个实际问题开始

**1. 怎样每 30 秒看到自己的 Ubuntu 指标？** 主应用运行时，`Monitor.start()` 触发一次同步，然后按 30 秒周期检查各 Hub，已在请求中的 Hub 会跳过。Mac 唤醒时也会触发检查。SwiftUI 仪表盘、菜单栏和 AppKit 桌面实时卡片观察同一个 `Monitor`，所以同一轮查询可供应多个视图。系统小组件在独立进程中运行，由 macOS 调度；项目把最新数据写进本机摘要，让扩展读取。WidgetKit 时间线的下次刷新请求设置为约 5 分钟后，实际显示时刻由系统决定。即便主应用轮询得更快，新采样仍取决于 Beszel Agent 与 Hub。[Apple 的 WidgetKit 刷新机制](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date/)

**2. 为什么放了三张卡，早先却都显示同一台机器？** 旧设计让所有实例读同一个 `focus`。1.2 的摘要还携带全部设备，每台用“本机 Hub 配置 UUID / Beszel 节点 ID”标识。右键编辑某张卡时，`DeviceOptions.appex` 从摘要枚举选项；WidgetKit 保存该实例的选择，`PanelWidget.appex` 使用 `configuration.device.identifier` 在摘要中取对应设备。显示名可以重名、改名。选择“跟随仪表盘”时才使用全局默认设备；指定设备被移除时，卡片会提示重新选择。这个版本实际使用 SiriKit 的 `INIntent`、`.intentdefinition` 和 WidgetKit 的 `IntentConfiguration`。[WidgetKit 配置类型](https://developer.apple.com/documentation/widgetkit/intentconfiguration) · [Intents 服务扩展](https://developer.apple.com/documentation/intents/inextension)

**3. 怎样分辨节点离线、Hub 失联和指标过高？** 节点在线状态取自 Beszel 的 `status`。打开通知后，连续两次成功观测中，同一节点由 `up` 变为 `down` 时发一次本机通知。Hub 请求失败时保留最近采样并标记连接异常。CPU、内存和磁盘则共用一个 `MetricPalette`，按原始值判断。刚好 20% 用低档色，刚好 60% 用中档色；默认三档分别为绿色、黄色和红色。历史图的线色区分指标，采样点颜色表达占用档位。改颜色不会触发掉线通知。[Beszel 字段定义（固定源码版本）](https://github.com/henrygd/beszel/blob/63592ccb7e104c853365cdfa1347b39437c93513/internal/site/src/types.d.ts)

## 从 Hub 到桌面的数据流

```text
Beszel Agent → 用户自己的 Beszel Hub
                         ↑ 登录、读取 systems / system_stats
                         │
                 Ubuntu Panel 主应用
                         ├─ Monitor → 仪表盘 / 菜单栏 / 30 秒桌面实时卡片
                         ├─ 历史查询 → 时间序列 → Swift Charts
                         ├─ 已知节点转为离线 → macOS 本地通知
                         └─ 原子写入 summary.json
                                    ├─ DeviceOptions.appex 枚举可选设备
                                    └─ PanelWidget.appex 绘制各张小组件
```

| 复现时要找的逻辑 | 文件与入口 | 需要保留的行为 |
| --- | --- | --- |
| 登录和请求 | `Sources/App/API.swift`，`Beszel`、`Vault` | 保留反向代理子路径；使用临时 URLSession；拒绝重定向；按本机 Hub ID 查钥匙串 |
| 轮询和失败恢复 | `Sources/App/Monitor.swift`，`poll`、`summary` | 分 Hub 请求；401/403 时重新登录再试；用版本标记丢弃已移除或重连前发出的旧结果 |
| 桌面布局 | `Desktop.swift`、`DeviceLayout.swift` | 按 Hub / 节点顺序排列；每行两张小卡，最后单独一台用宽卡；按设备数适配高度 |
| 配色 | `Models.swift`、`Card.swift`、`PaletteEditor.swift` | 颜色保存为三组 sRGB 字节，同步写入摘要。无值显示破折号，旧摘要用默认色 |
| 历史曲线 | `Dashboard.swift` 的 `Detail` | 按设备和时间范围取样，间隔超过预期的 1.6 倍时另起线段，避免画出跨缺口的假趋势 |
| 小组件配置 | `PanelWidget.swift`、`DeviceIntent.swift`、`DeviceOptions.swift` | 每实例独立选设备；小号与中号共用卡片视图；两个扩展各有自己的 Info.plist |
| 装配应用 | `Scripts/build.zsh`、`Resources/` | 为两个架构编译，`lipo` 合并；扩展链接入口为 `_NSExtensionMain`；先签扩展，再签主应用 |

### 接口、字段与数据保存

以下路径接在用户填写的 Hub 基础地址之后。普通用户只读取该账号可见的节点。Beszel 使用 PocketBase API；下表的集合和字段来自 Beszel，分页、令牌头及认证语义来自 PocketBase。[Beszel REST API](https://beszel.dev/guide/rest-api) · [PocketBase 记录接口](https://pocketbase.io/docs/api-records/)

| 请求 | 输入 | 读取结果 |
| --- | --- | --- |
| `POST api/collections/users/auth-with-password` | JSON 的 `identity` 和 `password` | `token` 放入后续请求的 `Authorization` 头 |
| `GET api/collections/systems/records` | `page`、`perPage=200`，按 `name,id` 排序 | 遍历 `totalPages`；每项的 `info.cpu`、`info.mp`、`info.dp` 分别对应 CPU、内存、磁盘的百分比 |
| `GET api/collections/system_stats/records` | 按 `system`、`type` 和 UTC 起点过滤，按 `created` 排序 | 读取 `created`、`stats.cpu/mp/dp`。1 小时用 `1m`，24 小时用 `20m`，7 天用 `120m` |

这里固定了上游源码引用，便于未来字段变化时对照。表中的时间范围和分桶类型对应 Beszel 界面的映射。[时间档位](https://github.com/henrygd/beszel/blob/63592ccb7e104c853365cdfa1347b39437c93513/internal/site/src/lib/utils.ts#L139-L168) · [分桶查询](https://github.com/henrygd/beszel/blob/63592ccb7e104c853365cdfa1347b39437c93513/internal/site/src/components/routes/system/chart-data.ts#L59-L74)

密码存入 macOS 钥匙串，令牌留在进程内存。本机偏好设置保存 Hub 地址、账号、最后成功的节点结果、排列和颜色。控件使用的 `~/Library/Application Support/UbuntuPanelWidget/summary.json` 是精简显示数据；应用原子写入，两个沙盒扩展按 entitlement 只读该目录。需要改共享路径时，须同时修改 `SharedSnapshot.file()` 与 `Resources/Widget.entitlements`。这份笔记取材于工程文件和测试样例，没有采集你的运行时摘要、Hub 地址、账号或钥匙串内容。[Apple 钥匙串服务](https://developer.apple.com/documentation/security/keychain_services)

## 从这份笔记还原工程

保留原始 UTF-8 Markdown，在 Mac 上将终端切换到笔记所在目录。执行下面整段命令。它用已有的 Python 3 标准库提取并校验 26 个文件，目标 `UbuntuPanel-rebuilt` 必须是尚未创建的新目录。已有完整工程的人可直接运行下一节的构建命令。

```zsh
python3 - "Ubuntu Panel 制作与复现笔记.md" "UbuntuPanel-rebuilt" <<'PY'
import hashlib
import re
import sys
from pathlib import Path

note = Path(sys.argv[1]).read_text(encoding="utf-8")
destination = Path(sys.argv[2])
pattern = r"^<!-- 文件 (.+?) ([0-9a-f]{64}) -->\n(.*?)^<!-- 文件结束 -->$"
records = re.findall(pattern, note, re.M | re.S)
if len(records) != 26:
    sys.exit("笔记不完整：应有 26 个文件。")
files = {}
for name, digest, block in records:
    path = Path(name)
    if path.is_absolute() or ".." in path.parts or path in files:
        sys.exit("文件路径无效：" + name)
    if name == "使用与换机指南.md":
        content = block
    else:
        opening, _, fenced = block.partition("\n")
        if not opening.startswith("````") or not fenced.endswith("````\n"):
            sys.exit("代码块不完整：" + name)
        content = fenced[:-5]
    data = content.encode("utf-8")
    if hashlib.sha256(data).hexdigest() != digest:
        sys.exit("校验失败：" + name)
    files[path] = data

# 所有内容校验通过后，才创建新的还原目录。
destination.mkdir(exist_ok=False)
for path, data in files.items():
    target = destination / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_bytes(data)
(destination / "Scripts/build.zsh").chmod(0o755)
print("已还原", len(files), "个文件到", destination.resolve())
PY
```

### 编译、测试、打包

进入还原出的目录，使用本机已有的 Apple 命令行开发工具。可先运行 `xcrun --find swiftc` 与 `xcrun --sdk macosx --show-sdk-path` 确认工具链可用。项目使用系统框架，构建脚本直接调用 Swift 编译器。

```zsh
cd UbuntuPanel-rebuilt
./Scripts/build.zsh
codesign --verify --deep --strict "Build/Ubuntu Panel.app"
for exe in "Build/Ubuntu Panel.app/Contents/MacOS/Ubuntu Panel" "Build/Ubuntu Panel.app/Contents/PlugIns/"*.appex/Contents/MacOS/*; do
    xcrun lipo -archs "$exe"
done
```

成功时得到 `Build/Ubuntu Panel.app`，三个可执行文件均应列出 `arm64` 和 `x86_64`。以下命令在同一工程目录中运行。接口测试使用模拟响应，可以在没有 Hub 凭据的情况下复验分页、档位、设备绑定和显示规则。

```zsh
set -e
mkdir -p Build
xcrun swiftc -parse-as-library Sources/Shared/Models.swift Sources/App/API.swift Tests/APIContract.swift -o Build/APIContract
Build/APIContract
xcrun swiftc -parse-as-library Sources/Shared/Models.swift Tests/MetricPalette.swift -o Build/MetricPaletteCheck
Build/MetricPaletteCheck

# 设备选择测试需要从应用包中读取 intentdefinition 资源。
test_bundle="Build/DeviceSelectionTest.app/Contents"
mkdir -p "$test_bundle/MacOS" "$test_bundle/Resources"
cp Resources/WidgetInfo.plist "$test_bundle/Info.plist"
cp Resources/PanelDevice.intentdefinition "$test_bundle/Resources/"
xcrun swiftc -parse-as-library Sources/Shared/Models.swift Sources/Intents/DeviceIntent.swift Tests/DeviceSelection.swift -o "$test_bundle/MacOS/PanelWidget"
"$test_bundle/MacOS/PanelWidget"

xcrun swiftc -parse-as-library Sources/Shared/*.swift Tests/ColorPreview.swift -o Build/ColorPreview
Build/ColorPreview "Build/配色预览.png"
```

生成换机包时，把整个应用和《使用与换机指南》放在同一压缩包内。首次实机联调再填写 Hub，在仪表盘确认同步时间和设备数，然后给三张系统小组件分别绑定三台设备。首次使用告警时需要允许系统通知。

```zsh
set -e
stage="$(mktemp -d)"
mkdir -p "$stage/Ubuntu Panel"
ditto "Build/Ubuntu Panel.app" "$stage/Ubuntu Panel/Ubuntu Panel.app"
cp "使用与换机指南.md" "$stage/Ubuntu Panel/"
ditto -c -k --keepParent "$stage/Ubuntu Panel" "Build/Ubuntu-Panel-macOS.zip"
```

### 复现时最容易遇到的现象

| 现象 | 先检查哪里 |
| --- | --- |
| 桌面三张卡显示同一台 | 逐张右键编辑这张 Ubuntu 小组件，检查“监控设备”是否全是“跟随仪表盘”。“编辑小组件…”会打开图库。 |
| 菜单栏有新值，系统卡片仍显示旧时间 | 先检查主应用的最近同步时间。系统卡片受 WidgetKit 调度；要观察 30 秒轮询效果，打开“展示全部设备”。 |
| 能登录网页，客户端报 404 或返回格式错误 | 核对最终 Hub 地址以及反向代理路径。客户端使用普通用户密码接口，拒绝跳转；只开放外部单点登录的账户需有可用的密码登录方式。 |
| 有卡片但编辑时看不到设备 | 先确认仪表盘已同步。源码构建要保留完整的两个扩展和意图资源，`DeviceOptions` 还需要读摘要的权限。 |
| 历史图有空段，或换机后看不到刚才的节点 | 空段先核对 Hub 中相应时段是否有采样。新 Mac 上确认网络或 VPN 可达、登录的是同一个 Hub 和账号。 |

<!-- 文件 使用与换机指南.md f34a96c3d5ab0634ee2e45f724cad6355f7d5122dfcb444b72d0bb196014fe43 -->
# Ubuntu Panel 使用与换机指南

## 在桌面同时看三台设备

**最快的方式**是打开仪表盘，在左下角把「桌面实时卡片」设为「展示全部设备」。三个节点会按两小一宽排在一起。Mac 保持唤醒且应用运行时，每 30 秒向 Hub 查询一次。将来增加节点，卡片会自动增加；屏幕放不下时可以滚动。

如果你已经像截图那样放好了两张小号和一张中号**系统小组件**，可以给它们各选一台设备，保留现有位置。

1. 打开一次新版 Ubuntu Panel，确认「全部节点」里能看到三台设备。
2. 在桌面**右键第一张卡片本身**，选编辑这张 Ubuntu 小组件的菜单项。点「监控设备」，选择第一台设备，然后点卡片外完成编辑。设备名后附有 Hub 名称。
3. 对第二张和第三张分别操作，选择另外两台。小号和中号都能单独保存选择，同一尺寸也可以显示不同节点。
4. 以后希望某张卡跟随软件里的星标，就在它的「监控设备」中选「跟随仪表盘」。

「编辑小组件…」会打开整个图库。需要**添加**卡片时才用这个入口，在图库搜索 Ubuntu Panel，选择小号或中号并拖到桌面。旧卡升级后若右键只有进入图库的选项，可先加一张新版卡确认有「监控设备」，再决定是否替换旧卡。系统控制这些卡片的刷新时间。[Apple 小组件说明](https://support.apple.com/zh-cn/guide/mac-help/mchl52be5da5/mac)

## 排列设备、更换关注节点

- **更改顺序**　在仪表盘左侧点「设备与排序」，用设备右边的上下箭头移动。接入多个 Hub 时，Hub 标题右边也有箭头。顺序保存在本机，用于仪表盘、设备选单和「展示全部设备」布局。
- **更换默认设备**　在「设备与排序」点设备左边的星标。菜单栏、单节点实时卡片和选择「跟随仪表盘」的系统小组件会一起切换。已单独绑定的系统小组件继续显示各自选定的设备。
- **临时切换**　点菜单栏波形图标 →「选择设备」，或右键应用的小号／中号实时卡片选择设备。「自动选择」优先显示已确认离线的节点。
- **摆放位置**　系统小组件可以分别在桌面拖动。应用的「展示全部设备」是一个整体，内部排列由「设备与排序」决定。如果只想保留系统小组件，将「桌面实时卡片」设为「关闭」。

## 日常监控

| 需要做什么 | 操作 |
| --- | --- |
| 接入或添加 Hub | 输入完整 Hub 地址、Beszel 登录邮箱和密码，点「连接 Hub」。有反向代理子路径时保留该路径。接入其他 Hub 用右上角「添加 Hub」。 |
| 自定义指标配色 | 在仪表盘左侧点「指标配色」，点击三个色块选择颜色，查看读数预览后点「保存」。默认 ≤20% 绿色、>20% 且 ≤60% 黄色、>60% 红色。实时卡片、菜单栏、仪表盘和历史采样点共用这组颜色；系统小组件会在 macOS 刷新后采用新颜色。 |
| 查看历史 | 单击节点卡片，选择「1 小时」「24 小时」或「7 天」。曲线取自对应 Hub，缺少采样的时间段会断开。 |
| 接收掉线提醒 | 打开左下角「节点掉线通知」并允许 macOS 发通知。应用观察到节点从在线变成离线时提醒一次。 |
| 关闭窗口后继续监控 | 关闭仪表盘窗口即可。菜单栏波形图标仍在，点它可以重新打开仪表盘。「退出」会停止本机轮询和告警。 |
| 开机后自动运行 | 如果需要，到「系统设置 → 通用 → 登录项」将 Ubuntu Panel 添加为登录时打开的应用。 |
| 排查旧数据 | 看卡片底部的同步时间。若显示 Hub 连接异常，在新网络中确认 Hub 可达，必要时连回原来的 VPN，然后在仪表盘点刷新或「重新连接」。实时卡片的 30 秒是查询间隔，指标的采样频率由 Beszel 决定。 |

## 换一台 Mac

**带走换机包即可。** 项目的 Build 文件夹中有 Ubuntu-Panel-macOS.zip，内含完整应用和本说明。适用于 macOS 14 或更高版本，应用、系统小组件及设备选择扩展均包含 Apple 芯片和 Intel 两种架构。

1. 把压缩包复制到新 Mac，双击解压，把 **Ubuntu Panel.app 整个应用**拖入新 Mac 的「应用程序」文件夹。从那里打开一次，以便 macOS 识别内置小组件。
2. 如果系统提示无法验证开发者，这是本地构建版本。确认文件来自你自己的换机包后，可按 Apple 的步骤在「系统设置 → 隐私与安全性」为这个应用选择「仍要打开」。[Apple 打开本地应用说明](https://support.apple.com/zh-cn/102445)
3. 在新 Mac 上连到能访问 Hub 的网络。逐个输入原来的 Hub 地址、账号和密码，看到节点数量和同步时间更新即表示接入成功。密码保存在各台 Mac 的钥匙串。应用包只含程序和说明。
4. 历史曲线会从原来的 Hub 重新读取。根据需要，在新 Mac 上重新设置配色、排序和星标、添加桌面卡片、允许通知并设置登录项。只复制换机包时，这些本机偏好需要重新设置。

如果只更新原来的 Mac，退出旧版后，把新版应用放回原来的位置再打开，已有的 Hub 配置会继续使用。如果钥匙串询问是否允许新版本读取此前保存的 Hub 密码，可以在确认是本次更新后允许。
<!-- 文件结束 -->

## 源码附录 · 可提取的原始工程文件

按文件名检索可直达实现。以下代码块包含完整文件；每个文件头的 SHA-256 用于还原校验。上文的使用指南也作为工程文件一并还原。

### Resources/App.entitlements

<!-- 文件 Resources/App.entitlements 97704a8960b4facceef54397a08fb5d0a456247c3627359215aa2a27df22656c -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict/>
</plist>
````
<!-- 文件结束 -->

### Resources/AppInfo.plist

<!-- 文件 Resources/AppInfo.plist 3caec1c0bbe67b5ca924f5c412b25033c324e2bbf406db6875450449cb08fa3a -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>Ubuntu Panel</string>
	<key>CFBundleExecutable</key>
	<string>Ubuntu Panel</string>
	<key>CFBundleIconFile</key>
	<string>Panel.icns</string>
	<key>CFBundleIdentifier</key>
	<string>local.ubuntupanel.monitor</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Ubuntu Panel</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.2</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key>
			<string>Ubuntu Panel</string>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>ubuntupanel</string>
			</array>
		</dict>
	</array>
	<key>CFBundleVersion</key>
	<string>4</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<true/>
	</dict>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
````
<!-- 文件结束 -->

### Resources/DeviceOptionsInfo.plist

<!-- 文件 Resources/DeviceOptionsInfo.plist 128165930eca76fa0f0dfa030bed511bc9538de28a06bcb238e84f413c48cea3 -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>监控设备</string>
	<key>CFBundleExecutable</key>
	<string>DeviceOptions</string>
	<key>CFBundleIdentifier</key>
	<string>local.ubuntupanel.monitor.devices</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>DeviceOptions</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>1.2</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleVersion</key>
	<string>4</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionAttributes</key>
		<dict>
			<key>IntentsSupported</key>
			<array>
				<string>PanelDeviceIntent</string>
			</array>
		</dict>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.intents-service</string>
		<key>NSExtensionPrincipalClass</key>
		<string>PanelDeviceHandler</string>
	</dict>
</dict>
</plist>
````
<!-- 文件结束 -->

### Resources/PanelDevice.intentdefinition

<!-- 文件 Resources/PanelDevice.intentdefinition 25df1615a3a652331f0e5b23da3aa874ccb47db5bb817ef797a57ae3dcc487cd -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>INEnums</key>
	<array/>
	<key>INIntentDefinitionModelVersion</key>
	<string>1.2</string>
	<key>INIntentDefinitionNamespace</key>
	<string>Upnl42</string>
	<key>INIntents</key>
	<array>
		<dict>
			<key>INIntentCategory</key>
			<string>information</string>
			<key>INIntentDescription</key>
			<string>选择这张小组件显示的设备</string>
			<key>INIntentDescriptionID</key>
			<string>devDesc</string>
			<key>INIntentEligibleForWidgets</key>
			<true/>
			<key>INIntentInternal</key>
			<true/>
			<key>INIntentLastParameterTag</key>
			<integer>1</integer>
			<key>INIntentName</key>
			<string>PanelDevice</string>
			<key>INIntentParameterCombinations</key>
			<dict>
				<key></key>
				<dict>
					<key>INIntentParameterCombinationIsPrimary</key>
					<true/>
					<key>INIntentParameterCombinationTitle</key>
					<string>选择设备</string>
					<key>INIntentParameterCombinationTitleID</key>
					<string>devOpt</string>
				</dict>
			</dict>
			<key>INIntentParameters</key>
			<array>
				<dict>
					<key>INIntentParameterConfigurable</key>
					<true/>
					<key>INIntentParameterDisplayName</key>
					<string>监控设备</string>
					<key>INIntentParameterDisplayNameID</key>
					<string>nodeLbl</string>
					<key>INIntentParameterDisplayPriority</key>
					<integer>1</integer>
					<key>INIntentParameterName</key>
					<string>device</string>
					<key>INIntentParameterObjectType</key>
					<string>PanelDeviceChoice</string>
					<key>INIntentParameterObjectTypeNamespace</key>
					<string>Upnl42</string>
					<key>INIntentParameterPromptDialogs</key>
					<array>
						<dict>
							<key>INIntentParameterPromptDialogCustom</key>
							<true/>
							<key>INIntentParameterPromptDialogType</key>
							<string>Configuration</string>
						</dict>
					</array>
					<key>INIntentParameterSupportsDynamicEnumeration</key>
					<true/>
					<key>INIntentParameterTag</key>
					<integer>1</integer>
					<key>INIntentParameterType</key>
					<string>Object</string>
				</dict>
			</array>
			<key>INIntentResponse</key>
			<dict>
				<key>INIntentResponseCodes</key>
				<array>
					<dict>
						<key>INIntentResponseCodeName</key>
						<string>success</string>
						<key>INIntentResponseCodeSuccess</key>
						<true/>
					</dict>
					<dict>
						<key>INIntentResponseCodeName</key>
						<string>failure</string>
					</dict>
				</array>
			</dict>
			<key>INIntentTitle</key>
			<string>选择监控设备</string>
			<key>INIntentTitleID</key>
			<string>pickDev</string>
			<key>INIntentType</key>
			<string>Custom</string>
			<key>INIntentVerb</key>
			<string>View</string>
		</dict>
	</array>
	<key>INTypes</key>
	<array>
		<dict>
			<key>INTypeDisplayName</key>
			<string>监控设备</string>
			<key>INTypeDisplayNameID</key>
			<string>devName</string>
			<key>INTypeInternal</key>
			<true/>
			<key>INTypeLastPropertyTag</key>
			<integer>99</integer>
			<key>INTypeName</key>
			<string>PanelDeviceChoice</string>
			<key>INTypeProperties</key>
			<array>
				<dict>
					<key>INTypePropertyDefault</key>
					<true/>
					<key>INTypePropertyDisplayPriority</key>
					<integer>1</integer>
					<key>INTypePropertyName</key>
					<string>identifier</string>
					<key>INTypePropertyTag</key>
					<integer>1</integer>
					<key>INTypePropertyType</key>
					<string>String</string>
				</dict>
				<dict>
					<key>INTypePropertyDefault</key>
					<true/>
					<key>INTypePropertyDisplayPriority</key>
					<integer>2</integer>
					<key>INTypePropertyName</key>
					<string>displayString</string>
					<key>INTypePropertyTag</key>
					<integer>2</integer>
					<key>INTypePropertyType</key>
					<string>String</string>
				</dict>
			</array>
		</dict>
	</array>
</dict>
</plist>
````
<!-- 文件结束 -->

### Resources/Widget.entitlements

<!-- 文件 Resources/Widget.entitlements 79a5f8b65a681e2828a5c8a53045da2aef311706c025fbb987bfc829c32fe752 -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.app-sandbox</key>
	<true/>
	<key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
	<array>
		<string>/Library/Application Support/UbuntuPanelWidget/</string>
	</array>
</dict>
</plist>
````
<!-- 文件结束 -->

### Resources/WidgetInfo.plist

<!-- 文件 Resources/WidgetInfo.plist eb2bc47cc15720d629df08d6c7624bb368b8884e0695506b8eb0ed499acbc0eb -->
````xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>PanelWidget</string>
	<key>CFBundleExecutable</key>
	<string>PanelWidget</string>
	<key>CFBundleIdentifier</key>
	<string>local.ubuntupanel.monitor.widget</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>PanelWidget</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>1.2</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>MacOSX</string>
	</array>
	<key>CFBundleVersion</key>
	<string>4</string>
	<key>INIntentsExtensionBundleIdentifier</key>
	<string>local.ubuntupanel.monitor.devices</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.widgetkit-extension</string>
	</dict>
</dict>
</plist>
````
<!-- 文件结束 -->

### Scripts/build.zsh

<!-- 文件 Scripts/build.zsh 315ac0fff6d54bd07266ac8c081a75282e5e68b77e70073671f12bb6efa06687 -->
````zsh
#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
app="$PWD/Build/Ubuntu Panel.app"
widget="$app/Contents/PlugIns/PanelWidget.appex"
handler="$app/Contents/PlugIns/DeviceOptions.appex"
for bundle in "$app" "$widget" "$handler"; do
    mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
    cp Resources/PanelDevice.intentdefinition "$bundle/Contents/Resources/"
done
cp Resources/AppInfo.plist "$app/Contents/Info.plist"
cp Resources/WidgetInfo.plist "$widget/Contents/Info.plist"
cp Resources/DeviceOptionsInfo.plist "$handler/Contents/Info.plist"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
opts=(-parse-as-library -swift-version 5 -O -sdk "$sdk")
ext=(-application-extension -Xlinker -e -Xlinker _NSExtensionMain)
xcrun swift Scripts/icon.swift Build/Panel.iconset
iconutil -c icns Build/Panel.iconset -o "$app/Contents/Resources/Panel.icns"
for arch in arm64 x86_64; do
    dest="$PWD/Build/$arch"
    mkdir -p "$dest"
    target=(-target "${arch}-apple-macosx14.0")
    xcrun swiftc "${opts[@]}" "${target[@]}" "${ext[@]}" Sources/Shared/*.swift Sources/Intents/DeviceIntent.swift Sources/Widget/*.swift -o "$dest/PanelWidget"
    xcrun swiftc "${opts[@]}" "${target[@]}" "${ext[@]}" Sources/Shared/Models.swift Sources/Intents/*.swift -o "$dest/DeviceOptions"
    xcrun swiftc "${opts[@]}" "${target[@]}" Sources/Shared/*.swift Sources/App/*.swift -o "$dest/Ubuntu Panel"
done
identity="${PANEL_SIGN_IDENTITY:--}"
for bundle in "$widget" "$handler" "$app"; do
    exe="$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$bundle/Contents/Info.plist")"
    xcrun lipo -create "Build/arm64/$exe" "Build/x86_64/$exe" -output "$bundle/Contents/MacOS/$exe"
    entitlements=Resources/Widget.entitlements
    if [[ "$bundle" == "$app" ]]; then entitlements=Resources/App.entitlements; fi
    codesign --force --sign "$identity" --entitlements "$entitlements" "$bundle"
done
codesign --verify --deep --strict "$app"
echo "已构建：$app"
````
<!-- 文件结束 -->

### Scripts/icon.swift

<!-- 文件 Scripts/icon.swift d006231db747fe7fbdaf41d61887bb4857cb8f84add7ead7c67bda93e8d45c05 -->
````swift
import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let context = NSGraphicsContext.current!.cgContext
        context.scaleBy(x: CGFloat(size)/128, y: CGFloat(size)/128)
        let tile = NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 114, height: 114), xRadius: 26, yRadius: 26)
        NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.23, blue: 0.17, alpha: 1), ending: .black)!.draw(in: tile, angle: -60)
        let green = NSColor(calibratedRed: 0.32, green: 0.88, blue: 0.46, alpha: 1)
        green.setFill()
        NSBezierPath(ovalIn: NSRect(x: 26, y: 87, width: 9, height: 9)).fill()
        for (i, length) in [68, 50, 59].enumerated() {
            (i == 1 ? NSColor.systemOrange : green).setFill()
            NSBezierPath(roundedRect: NSRect(x: 26, y: 67-i*17, width: length, height: 6), xRadius: 3, yRadius: 3).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let filename = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(filename))
    }
}
````
<!-- 文件结束 -->

### Sources/App/API.swift

<!-- 文件 Sources/App/API.swift 9ce6b68334252c1eeffbe9af5d15dd8feee180a6d1f2b11e6589138db7ff571e -->
````swift
import Foundation
import Security

enum APIError: LocalizedError {
    case http(Int)
    var errorDescription: String? {
        switch self {
        case .http(400): return "Hub 拒绝了请求（400），请核对账号、密码及 Hub 地址。"
        case .http(401), .http(403): return "登录失效或访问受限，请重新连接 Hub。"
        case .http(404): return "找不到 Beszel 接口，请检查 Hub 地址和反向代理路径。"
        case let .http(code): return "Hub 返回 HTTP \(code)。"
        }
    }
}

final class DirectOnly: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // 拒绝重定向，确保认证请求只到用户填写的地址。
        completionHandler(nil)
    }
}

struct Beszel {
    static let direct: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
    }()
    let base: URL
    let session: URLSession
    init(_ base: URL, session: URLSession = direct) { self.base = base; self.session = session }

    static func address(_ raw: String) throws -> URL {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: input), let scheme = parts.scheme?.lowercased(),
              ["https", "http"].contains(scheme), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw PanelError("请输入含 https:// 或 http:// 的完整 Hub 地址。") }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { throw PanelError("Hub 地址无效。") }
        return url
    }

    private func request<T: Decodable>(_ path: String, token: String? = nil, query: [URLQueryItem] = [],
                                       body: [String:String]? = nil) async throws -> T {
        guard var url = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        else { throw PanelError("无法构建接口地址。") }
        url.queryItems = query.isEmpty ? nil : query
        guard let endpoint = url.url else { throw PanelError("无法构建查询地址。") }
        var req = URLRequest(url: endpoint)
        if let token { req.setValue(token, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PanelError("Hub 未返回 HTTP 响应。") }
        guard (200...299).contains(http.statusCode) else { throw APIError.http(http.statusCode) }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PanelError("返回格式与 Beszel 不符，请检查 Hub 地址与版本。") }
    }

    func login(_ account: String, _ password: String) async throws -> String {
        struct Auth: Decodable { let token: String }
        let result: Auth = try await request("api/collections/users/auth-with-password",
                                              body: ["identity": account, "password": password])
        guard !result.token.isEmpty else { throw PanelError("Hub 未返回登录令牌。") }
        return result.token
    }

    private struct Page<T: Decodable>: Decodable { let items: [T]; let totalPages: Int }
    private func list<T: Decodable>(_ collection: String, token: String, query: [URLQueryItem]) async throws -> [T] {
        var all: [T] = [], number = 1
        while true {
            try Task.checkCancellation()
            let page: Page<T> = try await request("api/collections/\(collection)/records", token: token,
                query: query + [.init(name: "page", value: String(number)), .init(name: "perPage", value: "200")])
            all.append(contentsOf: page.items)
            if number >= page.totalPages || page.items.isEmpty { return all }
            number += 1
        }
    }

    func systems(_ token: String) async throws -> [Server] {
        try await list("systems", token: token, query: [.init(name: "sort", value: "name,id"),
            .init(name: "fields", value: "id,name,host,status,info,updated")])
    }

    func history(_ id: String, _ span: Span, token: String, now: Date = Date()) async throws -> [HistoryRecord] {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else { throw PanelError("节点编号无效。") }
        let stamp = Self.formatter().string(from: now.addingTimeInterval(-span.seconds)).replacingOccurrences(of: "T", with: " ")
        let filter = "system='\(id)' && type='\(span.type)' && created >= '\(stamp)'"
        return try await list("system_stats", token: token, query: [.init(name: "filter", value: filter),
            .init(name: "sort", value: "created"), .init(name: "fields", value: "created,stats")])
    }
    static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
}

enum Vault {
    static func query(_ id: UUID) -> [String:Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.ubuntupanel.hub",
         kSecAttrAccount as String: id.uuidString]
    }
    static func password(_ id: UUID) throws -> String {
        var q = query(id)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &result)
        guard code == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8)
        else { throw PanelError("无法读取钥匙串（\(code)），请重新连接 Hub。") }
        return value
    }
    static func save(_ password: String, id: UUID) throws {
        let value = [kSecValueData as String: Data(password.utf8)]
        var code = SecItemUpdate(query(id) as CFDictionary, value as CFDictionary)
        if code == errSecItemNotFound {
            var new = query(id).merging(value) { _, rhs in rhs }
            new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            code = SecItemAdd(new as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw PanelError("密码未能保存到钥匙串（\(code)）。") }
    }
    static func remove(_ id: UUID) throws {
        let code = SecItemDelete(query(id) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw PanelError("无法移除钥匙串条目（\(code)）。") }
    }
}
````
<!-- 文件结束 -->

### Sources/App/Dashboard.swift

<!-- 文件 Sources/App/Dashboard.swift 81bef2354cce7616389188ff42842dc6ea32c783c685db95d7f67cceebbf40eb -->
````swift
import SwiftUI
import Charts

struct Plaque: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(16).background(RoundedRectangle(cornerRadius: 13).fill(Ink.panel))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.line))
    }
}
extension View { func plaque() -> some View { modifier(Plaque()) } }

struct HubForm: View {
    @ObservedObject var store: Monitor
    var hub: Hub?
    var finished: () -> Void
    var canCancel = true
    @State private var name = ""
    @State private var raw = ""
    @State private var account = ""
    @State private var password = ""
    @State private var busy = false
    @State private var issue: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label(hub == nil ? "接入 Beszel Hub" : "重新连接 Hub", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 21, weight: .bold))
            Text("使用 Beszel 账号登录，自动读取该账号可见的所有节点。")
                .font(.callout).foregroundStyle(Ink.muted)
            field("Hub 地址", "https://beszel.example.com", $raw)
            field("显示名称（选填）", "例如：OCI 东京", $name)
            field("账号", "Beszel 登录邮箱", $account)
            VStack(alignment: .leading, spacing: 5) {
                Text("密码").font(.caption).foregroundStyle(Ink.muted)
                SecureField("Beszel 登录密码", text: $password).textFieldStyle(.roundedBorder)
                    .onSubmit { submit() }
            }
            if raw.lowercased().hasPrefix("http://") {
                Label("此地址使用明文 HTTP 传输登录信息。", systemImage: "lock.open").font(.caption).foregroundStyle(Ink.gold)
            }
            if let issue { Text(issue).font(.callout).foregroundStyle(Ink.red).textSelection(.enabled) }
            HStack {
                Image(systemName: "key.fill").foregroundStyle(Ink.mint)
                Text("密码保存在这台 Mac 的钥匙串").font(.caption).foregroundStyle(Ink.muted)
                Spacer()
                if canCancel { Button("取消", action: finished).disabled(busy) }
                Button(busy ? "连接中…" : "连接 Hub", action: submit)
                    .buttonStyle(.borderedProminent).tint(Ink.mint).foregroundStyle(.black)
                    .disabled(busy || raw.isEmpty || account.isEmpty || password.isEmpty)
            }
        }.padding(26).frame(width: 460).background(Ink.panel).onAppear {
            if let hub { name = hub.name; raw = hub.base.absoluteString; account = hub.account }
        }.interactiveDismissDisabled(busy).preferredColorScheme(.dark)
    }
    private func field(_ label: String, _ prompt: String, _ binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(Ink.muted)
            TextField(prompt, text: binding).textFieldStyle(.roundedBorder)
        }
    }
    private func submit() {
        guard !busy, !raw.isEmpty, !account.isEmpty, !password.isEmpty else { return }
        busy = true
        issue = nil
        Task {
            defer { busy = false }
            do { try await store.connect(name: name, raw: raw, account: account, password: password, existing: hub?.id)
                password = ""; finished()
            } catch { issue = error.localizedDescription }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var store: Monitor
    @State private var filter: UUID?
    @State private var selected: NodeRef?
    @State private var layout = false
    @State private var colors = false
    @State private var form = false
    @State private var edit: Hub?
    @State private var removing: Hub?
    @State private var query = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 9) {
                    Image(systemName: "waveform.path.ecg.rectangle.fill").font(.system(size: 27)).foregroundStyle(Ink.mint)
                    Text("Ubuntu Panel").font(.system(size: 18, weight: .semibold, design: .rounded))
                }
                sideButton("全部节点", "square.grid.2x2", nil)
                HStack { Text("HUB").font(.caption.bold()).tracking(2).foregroundStyle(Ink.muted); Spacer()
                    Button { edit = nil; form = true } label: { Image(systemName: "plus") }.help("添加 Hub")
                }.buttonStyle(.plain)
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(store.hubs) { h in
                            sideButton(h.name, "server.rack", h.id).contextMenu {
                                Button("重新连接") { edit = h; form = true }
                                Button("移除 Hub…") { removing = h }
                            }
                        }
                    }
                }
                Divider()
                Button { layout = true } label: { Label("设备与排序", systemImage: "arrow.up.arrow.down") }
                    .disabled(store.hubs.isEmpty)
                Button { colors = true } label: { Label("指标配色", systemImage: "paintpalette") }
                DesktopPicker(store: store).pickerStyle(.menu)
                Toggle("节点掉线通知", isOn: Binding(get: { store.alerts }, set: { _ in Task { await store.toggleAlerts() } }))
                    .toggleStyle(.switch).controlSize(.small)
            }.padding(16).frame(width: 208).background(Ink.panel)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("节点监控").font(.caption.bold()).foregroundStyle(Ink.mint)
                        Text(selected != nil ? "节点详情" : (store.hubs.first { $0.id == filter }?.name ?? "全部节点"))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                    }
                    Spacer()
                    if !store.hubs.isEmpty {
                        Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                            .help("立即同步所有 Hub").disabled(!store.active.isEmpty)
                        Button("添加 Hub") { edit = nil; form = true }
                    }
                }.padding(.horizontal, 24).padding(.vertical, 17)
                Divider()
                if store.hubs.isEmpty {
                    Spacer()
                    HStack { Spacer(); HubForm(store: store, finished: {}, canCancel: false).clipShape(RoundedRectangle(cornerRadius: 16)); Spacer() }
                    Spacer()
                } else if let ref = selected, let hub = store.hubs.first(where: { $0.id == ref.hub }),
                          let node = store.states[ref.hub]?.nodes.first(where: { $0.id == ref.node }) {
                    Detail(store: store, hub: hub, node: node, back: { selected = nil }).id(ref)
                } else {
                    list
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.base)
        }.foregroundStyle(.white).tint(Ink.mint).frame(minWidth: 810, minHeight: 580)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $colors) { PaletteEditor(store: store) }
        .sheet(isPresented: $layout) { DeviceLayout(store: store) }
        .sheet(isPresented: $form) { HubForm(store: store, hub: edit, finished: { form = false }) }
        .alert("移除这个 Hub？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { if let h = removing { store.remove(h); filter = nil; selected = nil } }
        } message: { Text("移除本机的连接、缓存和密码。Beszel 服务器上的数据会保留。") }
        .alert("Ubuntu Panel", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好") { store.message = nil }
        } message: { Text(store.message ?? "") }
    }

    private func sideButton(_ title: String, _ icon: String, _ id: UUID?) -> some View {
        Button { filter = id; selected = nil } label: {
            HStack { Image(systemName: icon); Text(title).lineLimit(1); Spacer()
                if let id, store.states[id]?.issue != nil { Circle().fill(Ink.gold).frame(width: 6, height: 6) }
            }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(filter == id ? Ink.mint.opacity(0.13) : Color.clear))
        }.buttonStyle(.plain).foregroundStyle(filter == id ? Ink.mint : .white)
    }

    private var filtered: [Hub] { store.hubs.filter { filter == nil || filter == $0.id } }
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let states = filtered.compactMap { store.states[$0.id] }
                let known = states.filter { $0.issue == nil }.flatMap(\.nodes)
                HStack(spacing: 12) {
                    count("节点总数", states.flatMap(\.nodes).count, .white)
                    count("在线", known.filter { $0.status == "up" }.count, Ink.mint)
                    count("离线", known.filter { $0.status == "down" }.count, Ink.red)
                }
                TextField("搜索节点名称或主机", text: $query).textFieldStyle(.roundedBorder)
                ForEach(filtered) { h in
                    let state = store.states[h.id] ?? HubState()
                    let matches = store.orderedNodes(h.id).filter { query.isEmpty || ($0.name + " " + ($0.host ?? "")).localizedCaseInsensitiveContains(query) }
                    HStack { Text(h.name).font(.headline); Spacer()
                        if let d = state.lastSuccess { Text("最近同步").font(.caption); Text(d, style: .time).font(.caption) }
                        Menu { Button("重新连接") { edit = h; form = true }; Button("移除 Hub…") { removing = h } }
                            label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    }.foregroundStyle(Ink.muted)
                    if let issue = state.issue { Label(issue, systemImage: "wifi.exclamationmark").font(.callout).foregroundStyle(Ink.gold) }
                    if matches.isEmpty { Text(query.isEmpty ? "此账号暂无可见节点" : "没有匹配的节点").foregroundStyle(Ink.muted) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 228), spacing: 12)], spacing: 12) {
                        ForEach(matches) { n in
                            let tile = Tile(hub: n.host ?? h.name, name: n.name, status: n.statusName, cpu: n.info?.cpu,
                                memory: n.info?.mp, disk: n.info?.dp, checked: state.lastSuccess, unavailable: state.issue != nil)
                            let summary = Summary(focus: tile, palette: store.palette)
                            Button { selected = NodeRef(hub: h.id, node: n.id) } label: {
                                FleetCard(value: summary, medium: true).padding(14).frame(height: 144)
                                    .background(cardBackground(summary)).clipShape(RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.line))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(24)
        }
    }

    private func count(_ label: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).foregroundStyle(Ink.muted).font(.caption)
            Text(String(n)).font(.system(size: 31, weight: .semibold, design: .rounded)).foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading).plaque()
    }
}

struct Detail: View {
    @ObservedObject var store: Monitor
    let hub: Hub
    let node: Server
    let back: () -> Void
    @State private var span: Span = .hour
    @State private var points: [Point] = []
    @State private var issue: String?
    @State private var loading = true
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
        let metric: String
        let segment: Int
    }
    var ref: NodeRef { NodeRef(hub: hub.id, node: node.id) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("返回节点列表", systemImage: "chevron.left", action: back)
                    Spacer()
                    Button(store.pinned == ref ? "取消置顶" : "置顶到小组件", systemImage: "pin") {
                        store.pinned = store.pinned == ref ? nil : ref
                    }
                }
                Text(node.name).font(.title.bold())
                Text([hub.name, node.host, node.info?.m, node.info?.k].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.callout).foregroundStyle(Ink.muted).textSelection(.enabled)
                if let issue = store.states[hub.id]?.issue { Label(issue, systemImage: "wifi.exclamationmark").foregroundStyle(Ink.gold) }
                HStack {
                    Label(node.statusName, systemImage: "circle.fill").foregroundStyle(node.status == "up" ? Ink.mint : Ink.gold)
                    Spacer()
                    if let updated = node.updated { Text("采样  " + updated).font(.caption).foregroundStyle(Ink.muted) }
                }
                HStack(spacing: 22) {
                    Meter(name: "CPU", value: node.info?.cpu, tint: store.palette.tint(node.info?.cpu))
                    Meter(name: "内存", value: node.info?.mp, tint: store.palette.tint(node.info?.mp))
                    Meter(name: "磁盘", value: node.info?.dp, tint: store.palette.tint(node.info?.dp))
                }.plaque()
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Text("历史占用率").font(.headline); Spacer()
                        Picker("范围", selection: $span) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }
                            .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    if let issue { Text(issue).foregroundStyle(Ink.gold) }
                    if points.isEmpty {
                        Text(loading ? "读取历史记录…" : (issue == nil ? "此时间范围暂无采样" : "历史记录暂不可用"))
                            .foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        Chart(points) { p in
                            LineMark(x: .value("时间", p.date), y: .value("占用率", p.value),
                                series: .value("采样段", p.metric + String(p.segment)))
                                .foregroundStyle(by: .value("指标", p.metric))
                            PointMark(x: .value("时间", p.date), y: .value("占用率", p.value))
                                .symbolSize(12).foregroundStyle(store.palette.tint(p.value))
                        }.chartYScale(domain: 0...100)
                        .chartForegroundStyleScale(["CPU": Ink.mint, "内存": Ink.gold, "磁盘": Color(red: 0.54, green: 0.69, blue: 0.97)])
                        .chartYAxisLabel("%").frame(height: 210)
                    }
                }.plaque()
            }.padding(24)
        }.task(id: span) {
            let range = span
            points = []; issue = nil; loading = true
            while !Task.isCancelled {
                do {
                    let records = try await store.history(ref, span: range)
                    try Task.checkCancellation()
                    let fmt = Beszel.formatter(), fallback = ISO8601DateFormatter()
                    var result: [Point] = [], last: Date?, segment = 0
                    for row in records {
                        let stamp = row.created.replacingOccurrences(of: " ", with: "T")
                        guard let d = fmt.date(from: stamp) ?? fallback.date(from: stamp) else { continue }
                        if let last, d.timeIntervalSince(last) > range.interval * 1.6 { segment += 1 }
                        last = d
                        for (m, v) in [("CPU", row.stats?.cpu), ("内存", row.stats?.mp), ("磁盘", row.stats?.dp)] {
                            if let v { result.append(Point(id: result.count, date: d, value: v, metric: m, segment: segment)) }
                        }
                    }
                    points = result; issue = nil
                } catch { if Task.isCancelled { return }; issue = error.localizedDescription }
                loading = false
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
}
````
<!-- 文件结束 -->

### Sources/App/Desktop.swift

<!-- 文件 Sources/App/Desktop.swift 0a5e2b63a6feacdcf952cb4efbb75031078ecf5f01a09f82327cc677209f862d -->
````swift
import AppKit
import Combine
import SwiftUI

@MainActor final class Desktop: ObservableObject {
    static let shared = Desktop()
    @Published var size = UserDefaults.standard.integer(forKey: "desktopSize")
    private var card: NSPanel?
    private var changes: AnyCancellable?
    private var lastCount: Int?
    func show(_ newSize: Int, store: Monitor) {
        changes?.cancel()
        lastCount = nil
        card?.orderOut(nil)
        card = nil
        size = newSize
        UserDefaults.standard.set(size, forKey: "desktopSize")
        guard size != 0 else { return }
        let medium = size == 2
        let rect = NSRect(x: 0, y: 0, width: newSize == 3 ? 356 : (medium ? 344 : 172), height: 172)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        if newSize == 3 {
            panel.contentView = NSHostingView(rootView: DesktopGrid(store: store))
        } else {
            panel.contentView = NSHostingView(rootView: LiveFace(store: store, medium: medium))
        }
        let saved = "UbuntuPanelDesktop\(newSize)"
        if !panel.setFrameUsingName(saved), let screen = NSScreen.main {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.maxX - rect.width - 24,
                                               y: screen.visibleFrame.maxY - 28))
        }
        panel.setFrameAutosaveName(saved)
        if newSize == 3 {
            fitGrid(panel, count: store.summary.total)
            changes = store.objectWillChange.sink { [weak self, weak panel, weak store] _ in
                Task { @MainActor in
                    if let self, let panel, let store { self.fitGrid(panel, count: store.summary.total) }
                }
            }
        }
        panel.orderFrontRegardless()
        card = panel
    }

    private func fitGrid(_ panel: NSPanel, count: Int) {
        guard count != lastCount, let bounds = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        lastCount = count
        let rows = max(1, (count + 1) / 2)
        let height = min(CGFloat(rows) * 178 - 10, max(168, bounds.height - 48))
        let x = min(max(panel.frame.minX, bounds.minX), bounds.maxX - 356)
        let top = max(min(panel.frame.maxY, bounds.maxY), bounds.minY + height)
        panel.setFrame(NSRect(x: x, y: top - height, width: 356, height: height), display: true)
    }
}

struct LiveFace: View {
    @ObservedObject var store: Monitor
    let medium: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { clock in
            FleetCard(value: store.summary, medium: medium, now: clock.date).padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(cardBackground(store.summary)))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Ink.line))
        }.contextMenu { DeviceMenu(store: store) }.preferredColorScheme(.dark)
    }
}

struct DesktopGrid: View {
    @ObservedObject var store: Monitor

    var body: some View {
        let summary = store.summary
        let devices = summary.devices ?? []
        ScrollView {
            VStack(spacing: 10) {
                if devices.isEmpty { tile(summary, medium: true) }
                ForEach(0..<((devices.count + 1) / 2), id: \.self) { row in
                    let i = row * 2
                    let single = i + 1 == devices.count
                    HStack(spacing: 12) {
                        tile(summary.selecting(devices[i].id), medium: single)
                        if !single { tile(summary.selecting(devices[i+1].id), medium: false) }
                    }
                }
            }.frame(maxWidth: .infinity)
        }.scrollIndicators(.hidden).preferredColorScheme(.dark)
    }

    private func tile(_ value: Summary, medium: Bool) -> some View {
        FleetCard(value: value, medium: medium).padding(14)
            .frame(width: medium ? 356 : 172, height: 168)
            .background(RoundedRectangle(cornerRadius: 20).fill(cardBackground(value)))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Ink.line))
    }
}

struct DesktopPicker: View {
    @ObservedObject var desktop = Desktop.shared
    @ObservedObject var store: Monitor
    var body: some View {
        Picker("桌面实时卡片", selection: Binding(get: { desktop.size }, set: { desktop.show($0, store: store) })) {
            Text("关闭").tag(0); Text("小号").tag(1); Text("中号").tag(2); Text("展示全部设备").tag(3)
        }
    }
}
````
<!-- 文件结束 -->

### Sources/App/DeviceLayout.swift

<!-- 文件 Sources/App/DeviceLayout.swift efae354821341550da93470a415b6239330c9e6d2a0af1a931399d1a8e25fd56 -->
````swift
import SwiftUI

struct DeviceLayout: View {
    @ObservedObject var store: Monitor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("设备与排序").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("星标设备显示在菜单栏、实时卡片和选择了「跟随仪表盘」的系统小组件中。")
                .font(.callout).foregroundStyle(Ink.muted)
            Button {
                store.pinned = nil
            } label: {
                Label("自动选择（优先离线设备）", systemImage: store.pinned == nil ? "checkmark.circle.fill" : "circle")
            }.buttonStyle(.plain).foregroundStyle(store.pinned == nil ? Ink.mint : .white)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(store.hubs) { hub in
                        HStack {
                            Text(hub.name).font(.headline)
                            Spacer()
                            if store.hubs.count > 1 {
                                arrows(first: hub.id == store.hubs.first?.id, last: hub.id == store.hubs.last?.id,
                                       label: "Hub") { store.moveHub(hub.id, by: $0) }
                            }
                        }
                        let nodes = store.orderedNodes(hub.id)
                        if nodes.isEmpty { Text("暂无可见设备").foregroundStyle(Ink.muted) }
                        ForEach(nodes) { node in
                            let ref = NodeRef(hub: hub.id, node: node.id)
                            HStack {
                                Button {
                                    store.pinned = store.pinned == ref ? nil : ref
                                } label: {
                                    Image(systemName: store.pinned == ref ? "star.fill" : "star")
                                        .foregroundStyle(store.pinned == ref ? Ink.gold : Ink.muted)
                                }.buttonStyle(.plain).accessibilityLabel("选择 " + node.name)
                                Text(node.name).lineLimit(1)
                                Spacer()
                                arrows(first: node.id == nodes.first?.id, last: node.id == nodes.last?.id,
                                       label: node.name) { store.moveNode(ref, by: $0) }
                            }.padding(.horizontal, 12).padding(.vertical, 7).background(Ink.panel, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }.padding(22).frame(width: 485, height: 440).background(Ink.base).preferredColorScheme(.dark)
    }
    private func arrows(first: Bool, last: Bool, label: String, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 7) {
            Button { move(-1) } label: { Image(systemName: "chevron.up") }.disabled(first).help("上移" + label)
            Button { move(1) } label: { Image(systemName: "chevron.down") }.disabled(last).help("下移" + label)
        }.controlSize(.small)
    }
}

struct DeviceMenu: View {
    @ObservedObject var store: Monitor
    var body: some View {
        Button { store.pinned = nil } label: {
            Label("自动选择", systemImage: store.pinned == nil ? "checkmark" : "circle")
        }
        ForEach(store.hubs) { hub in
            Section(hub.name) {
                ForEach(store.orderedNodes(hub.id)) { node in
                    let ref = NodeRef(hub: hub.id, node: node.id)
                    Button { store.pinned = ref } label: {
                        Label(node.name, systemImage: store.pinned == ref ? "checkmark" : "server.rack")
                    }
                }
            }
        }
    }
}
````
<!-- 文件结束 -->

### Sources/App/Monitor.swift

<!-- 文件 Sources/App/Monitor.swift cecd62c6183763625784b6e9d2fd11ba6ed594c82574add314f33ea0b036645a -->
````swift
import AppKit
import SwiftUI
import UserNotifications
import WidgetKit


@MainActor final class Monitor: ObservableObject {
    @Published private(set) var hubs: [Hub]
    @Published private(set) var states: [UUID:HubState]
    @Published private(set) var active: Set<UUID> = []
    @Published private var ordering: [UUID:[String]]
    @Published var pinned: NodeRef? { didSet { save(); publishWidget(force: true) } }
    @Published var palette: MetricPalette {
        didSet {
            guard oldValue != palette else { return }
            defaults.set(try? JSONEncoder().encode(palette), forKey: "metricPalette")
            publishWidget(force: true)
        }
    }
    @Published var alerts: Bool { didSet { defaults.set(alerts, forKey: "alerts") } }
    @Published var message: String?
    private let defaults = UserDefaults.standard
    private var tokens: [UUID:String] = [:]
    private var versions: [UUID:UUID] = [:]
    private var loop: Task<Void,Never>?
    private var lastWidget = Date.distantPast
    private var widgetSignature = ""
    private var wakeObserver: NSObjectProtocol?

    init() {
        let d = UserDefaults.standard
        func read<T: Decodable>(_ key: String, _ fallback: T) -> T {
            d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        hubs = read("hubs", [])
        states = read("states", [:])
        ordering = read("nodeOrder", [:])
        pinned = read("pinned", nil as NodeRef?)
        palette = read("metricPalette", .standard)
        alerts = d.bool(forKey: "alerts")
        for key in states.keys { states[key]?.issue = "等待本次连接" }
    }

    func start() {
        guard loop == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.refresh() } }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
        publishWidget(force: true)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(hubs), forKey: "hubs")
        defaults.set(try? JSONEncoder().encode(states), forKey: "states")
        defaults.set(try? JSONEncoder().encode(ordering), forKey: "nodeOrder")
        defaults.set(try? JSONEncoder().encode(pinned), forKey: "pinned")
    }

    func connect(name: String, raw: String, account: String, password: String, existing: UUID?) async throws {
        let url = try Beszel.address(raw)
        let identity = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identity.isEmpty, !password.isEmpty else { throw PanelError("请填写账号和密码。") }
        let api = Beszel(url)
        let token = try await api.login(identity, password)
        let nodes = try await api.systems(token)
        if let existing, !hubs.contains(where: { $0.id == existing }) { throw PanelError("此 Hub 已移除。") }
        if hubs.contains(where: { $0.base == url && $0.account == identity && $0.id != existing }) {
            throw PanelError("此 Hub 和账号已添加。")
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hub = Hub(id: existing ?? UUID(), name: title.isEmpty ? (url.host ?? "Hub") : title, base: url, account: identity)
        try Vault.save(password, id: hub.id)
        versions[hub.id] = UUID()
        active.remove(hub.id)
        tokens[hub.id] = token
        if let i = hubs.firstIndex(where: { $0.id == hub.id }) { hubs[i] = hub } else { hubs.append(hub) }
        states[hub.id] = HubState(nodes: nodes, lastSuccess: Date(), issue: nil)
        save()
        publishWidget(force: true)
    }

    func remove(_ hub: Hub) {
        do { try Vault.remove(hub.id) } catch { message = error.localizedDescription; return }
        versions.removeValue(forKey: hub.id)
        hubs.removeAll { $0.id == hub.id }
        states.removeValue(forKey: hub.id)
        ordering.removeValue(forKey: hub.id)
        tokens.removeValue(forKey: hub.id)
        active.remove(hub.id)
        if pinned?.hub == hub.id { pinned = nil }
        save()
        publishWidget(force: true)
    }

    func refresh() {
        for hub in hubs where !active.contains(hub.id) {
            let version = versions[hub.id] ?? UUID()
            versions[hub.id] = version
            active.insert(hub.id)
            Task { await poll(hub, version: version) }
        }
    }

    private func poll(_ hub: Hub, version: UUID) async {
        let api = Beszel(hub.base)
        defer { if versions[hub.id] == version { active.remove(hub.id) } }
        do {
            var token: String
            if let cached = tokens[hub.id] { token = cached }
            else { token = try await api.login(hub.account, Vault.password(hub.id)) }
            let nodes: [Server]
            do { nodes = try await api.systems(token) }
            catch APIError.http(401), APIError.http(403) {
                token = try await api.login(hub.account, Vault.password(hub.id))
                nodes = try await api.systems(token)
            }
            guard versions[hub.id] == version else { return }
            tokens[hub.id] = token
            let previous = states[hub.id]?.nodes ?? []
            if alerts {
                let old = Dictionary(previous.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
                for node in nodes where node.status == "down" && old[node.id] == "up" {
                    notify(title: "\(node.name) 已离线", body: "\(hub.name) · Beszel 已确认节点掉线。")
                }
            }
            states[hub.id] = HubState(nodes: nodes, lastSuccess: Date(), issue: nil)
        } catch {
            guard versions[hub.id] == version else { return }
            states[hub.id, default: HubState()].issue = error.localizedDescription
        }
        save()
        publishWidget()
    }

    func history(_ ref: NodeRef, span: Span) async throws -> [HistoryRecord] {
        guard let hub = hubs.first(where: { $0.id == ref.hub }) else { throw PanelError("找不到 Hub。") }
        let api = Beszel(hub.base)
        let token: String
        if let cached = tokens[hub.id] { token = cached }
        else { token = try await api.login(hub.account, Vault.password(hub.id)) }
        do { return try await api.history(ref.node, span, token: token) }
        catch APIError.http(401), APIError.http(403) {
            let renewed = try await api.login(hub.account, Vault.password(hub.id))
            return try await api.history(ref.node, span, token: renewed)
        }
    }

    func toggleAlerts() async {
        if alerts { alerts = false; return }
        do {
            alerts = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if !alerts { message = "请在“系统设置 → 通知 → Ubuntu Panel”中允许通知。" }
        } catch { message = error.localizedDescription }
    }
    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: UUID().uuidString, content: content, trigger: nil)) { _ in }
    }

    func orderedNodes(_ hub: UUID) -> [Server] {
        let nodes = states[hub]?.nodes ?? []
        let order = ordering[hub] ?? []
        guard !order.isEmpty else { return nodes }
        let ranks = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return nodes.enumerated().sorted {
            (ranks[$0.element.id] ?? Int.max, $0.offset) < (ranks[$1.element.id] ?? Int.max, $1.offset)
        }.map(\.element)
    }

    func moveNode(_ ref: NodeRef, by step: Int) {
        var ids = orderedNodes(ref.hub).map(\.id)
        guard let i = ids.firstIndex(of: ref.node), ids.indices.contains(i + step) else { return }
        ids.swapAt(i, i + step)
        ordering[ref.hub] = ids
        save()
        publishWidget(force: true)
    }

    func moveHub(_ id: UUID, by step: Int) {
        guard let i = hubs.firstIndex(where: { $0.id == id }), hubs.indices.contains(i + step) else { return }
        hubs.swapAt(i, i + step)
        save()
        publishWidget(force: true)
    }

    var summary: Summary {
        var result = Summary(palette: palette)
        result.devices = []
        result.hubs = hubs.count
        var first: Tile?, down: Tile?, selected: Tile?
        for hub in hubs {
            guard let s = states[hub.id] else { continue }
            if s.issue != nil { result.failed += 1 }
            if let checked = s.lastSuccess { result.checked = max(checked, result.checked ?? .distantPast) }
            for n in orderedNodes(hub.id) {
                result.total += 1
                if s.issue == nil {
                    if n.status == "up" { result.online += 1 }
                    if n.status == "down" { result.offline += 1 }
                }
                let tile = Tile(hub: hub.name, name: n.name, status: n.statusName, cpu: n.info?.cpu,
                    memory: n.info?.mp, disk: n.info?.dp, checked: s.lastSuccess, unavailable: s.issue != nil)
                result.devices?.append(DeviceSnapshot(id: NodeRef(hub: hub.id, node: n.id).key, tile: tile))
                if first == nil || (first?.unavailable == true && !tile.unavailable) { first = tile }
                if n.status == "down" && s.issue == nil && down == nil { down = tile }
                if pinned == NodeRef(hub: hub.id, node: n.id) { selected = tile }
            }
        }
        result.focus = selected ?? down ?? first
        return result
    }

    private func publishWidget(force: Bool = false) {
        let value = summary
        do { try SharedSnapshot.write(value) }
        catch {
            if !hubs.isEmpty { message = "系统小组件共享失败：\(error.localizedDescription)" }
            return
        }
        let deviceSignature = (value.devices ?? []).map { [$0.id, $0.tile.name, $0.tile.hub, $0.tile.status, String($0.tile.unavailable)].joined(separator: "|") }.joined(separator: ";")
        let signature = deviceSignature + "/\(value.hubs)/\(value.total)/\(value.online)/\(value.offline)/\(value.failed)/\(value.focus?.name ?? "")"
        if force || signature != widgetSignature || Date().timeIntervalSince(lastWidget) >= 300 {
            lastWidget = Date()
            widgetSignature = signature
            WidgetCenter.shared.reloadTimelines(ofKind: SharedSnapshot.kind)
        }
    }
}
````
<!-- 文件结束 -->

### Sources/App/PaletteEditor.swift

<!-- 文件 Sources/App/PaletteEditor.swift 72b394cf3959587dfecd651889f28df8fd8aef2fddeed7b6c09e3e9924ea972e -->
````swift
import AppKit
import SwiftUI

struct PaletteEditor: View {
    @ObservedObject var store: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MetricPalette

    init(store: Monitor) {
        self.store = store
        _draft = State(initialValue: store.palette)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("指标配色").font(.title2.bold())
            Text("按实际占用率为 CPU、内存和磁盘着色。").foregroundStyle(Ink.muted)
            row("20% 及以下", sample: 20, color: $draft.low)
            row("超过 20%，至 60%", sample: 60, color: $draft.middle)
            row("超过 60%", sample: 85, color: $draft.high)
            Divider()
            HStack {
                Button("恢复默认颜色") { draft = .standard }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { store.palette = draft; dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 435).preferredColorScheme(.dark)
    }

    private func row(_ label: String, sample: Double, color: Binding<RGB>) -> some View {
        HStack(spacing: 16) {
            Text(label).frame(width: 138, alignment: .leading)
            Meter(name: "示例", value: sample, tint: draft.tint(sample))
            ColorPicker(label, selection: Binding(
                get: { color.wrappedValue.color },
                set: { chosen in
                    guard let rgb = NSColor(chosen).usingColorSpace(.sRGB) else { return }
                    func channel(_ v: CGFloat) -> UInt8 { UInt8((max(0, min(1, v)) * 255).rounded()) }
                    color.wrappedValue = RGB(red: channel(rgb.redComponent),
                        green: channel(rgb.greenComponent), blue: channel(rgb.blueComponent))
                }), supportsOpacity: false).labelsHidden().accessibilityLabel(label + "颜色")
        }
    }
}
````
<!-- 文件结束 -->

### Sources/App/UbuntuPanel.swift

<!-- 文件 Sources/App/UbuntuPanel.swift f698295435695986f5bf80b1c4704e5945482dcbf051b9e4b2673201537c2fc9 -->
````swift
import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

struct MenuPanel: View {
    @ObservedObject var store: Monitor
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack { Image(systemName: "waveform.path.ecg").foregroundStyle(Ink.mint); Text("Ubuntu Panel").font(.headline)
                Spacer(); Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("立即同步") }
            FleetCard(value: store.summary, medium: true).padding(12).frame(height: 139)
                .background(cardBackground(store.summary)).clipShape(RoundedRectangle(cornerRadius: 10))
            if store.summary.failed > 0 { Label("\(store.summary.failed) 个 Hub 连接异常", systemImage: "wifi.exclamationmark").foregroundStyle(Ink.gold) }
            if store.summary.total > 0 { Text("\(store.hubs.count) 个 Hub   ·   \(store.summary.total) 个节点   ·   \(store.summary.offline) 台离线").font(.caption).foregroundStyle(Ink.muted) }
            Menu("选择设备") { DeviceMenu(store: store) }
            DesktopPicker(store: store)
            Divider()
            HStack {
                Button("打开仪表盘") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "dashboard") }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(16).frame(width: 320).background(Ink.base).preferredColorScheme(.dark)
    }
}

@main struct UbuntuPanel: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store: Monitor
    init() {
        let model = Monitor()
        _store = StateObject(wrappedValue: model)
        model.start()
        if Desktop.shared.size != 0 { Desktop.shared.show(Desktop.shared.size, store: model) }
    }
    var body: some Scene {
        Window("Ubuntu Panel", id: "dashboard") {
            Dashboard(store: store).onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
        }.defaultSize(width: 1000, height: 665).windowResizability(.contentMinSize)
        MenuBarExtra {
            MenuPanel(store: store)
        } label: {
            Image(systemName: store.summary.offline > 0 || store.summary.failed > 0 ? "exclamationmark.circle" : "waveform.path.ecg")
                .accessibilityLabel("Ubuntu 节点监控")
        }.menuBarExtraStyle(.window)
    }
}
````
<!-- 文件结束 -->

### Sources/Intents/DeviceIntent.swift

<!-- 文件 Sources/Intents/DeviceIntent.swift 601dea8e55905511fe46486e0a0f6cd3b9648b1de87556ec142125a691295f75 -->
````swift
import Intents

@objc(PanelDeviceChoice)
final class PanelDeviceChoice: INObject {}

@objc(PanelDeviceIntent)
final class PanelDeviceIntent: INIntent {
    @NSManaged var device: PanelDeviceChoice?
}
````
<!-- 文件结束 -->

### Sources/Intents/DeviceOptions.swift

<!-- 文件 Sources/Intents/DeviceOptions.swift e8d174419b5b11b7ebc6f784759d948fd4bdfa236c70cfcd7387183d00895321 -->
````swift
import Intents

@objc(PanelDeviceIntentHandling)
protocol PanelDeviceIntentHandling: NSObjectProtocol {
    @objc(provideDeviceOptionsCollectionForPanelDevice:withCompletion:)
    func provideDevices(for intent: PanelDeviceIntent, completion: @escaping (INObjectCollection<PanelDeviceChoice>?, Error?) -> Void)
    @objc(defaultDeviceForPanelDevice:)
    func defaultDevice(for intent: PanelDeviceIntent) -> PanelDeviceChoice?
}

@objc(PanelDeviceHandler)
final class PanelDeviceHandler: INExtension, PanelDeviceIntentHandling {
    override func handler(for intent: INIntent) -> Any { self }

    func defaultDevice(for intent: PanelDeviceIntent) -> PanelDeviceChoice? {
        PanelDeviceChoice(identifier: "automatic", display: "跟随仪表盘")
    }

    func provideDevices(for intent: PanelDeviceIntent, completion: @escaping (INObjectCollection<PanelDeviceChoice>?, Error?) -> Void) {
        var options = [PanelDeviceChoice(identifier: "automatic", display: "跟随仪表盘")]
        for device in SharedSnapshot.read()?.devices ?? [] {
            options.append(PanelDeviceChoice(identifier: device.id, display: device.tile.name + " · " + device.tile.hub))
        }
        completion(INObjectCollection(items: options), nil)
    }
}
````
<!-- 文件结束 -->

### Sources/Shared/Card.swift

<!-- 文件 Sources/Shared/Card.swift 1cc8371fa1a2e807e02ef3b16ee4109b93936cf7e3ad699cdb5f057fc939c293 -->
````swift
import SwiftUI

enum Ink {
    static let base = Color(red: 0.086, green: 0.094, blue: 0.094)
    static let panel = Color(red: 0.124, green: 0.133, blue: 0.133)
    static let line = Color.white.opacity(0.12)
    static let mint = Color(red: 0.30, green: 0.87, blue: 0.43)
    static let gold = Color(red: 0.99, green: 0.72, blue: 0.28)
    static let red = Color(red: 0.99, green: 0.40, blue: 0.38)
    static let muted = Color(red: 0.66, green: 0.73, blue: 0.73)
}

extension RGB {
    var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}

extension MetricPalette {
    func tint(_ value: Double?) -> Color { rgb(for: value)?.color ?? Ink.muted }
}

func cardBackground(_ value: Summary) -> LinearGradient {
    let offline = value.focus?.status == "离线"
    let corner = offline ? Color(red: 0.27, green: 0.12, blue: 0.12) : Color(red: 0.12, green: 0.20, blue: 0.14)
    return LinearGradient(colors: [corner, Ink.panel, Ink.base], startPoint: .topTrailing, endPoint: .bottomLeading)
}

struct Meter: View {
    let name: String
    let value: Double?
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(name); Spacer(minLength: 3); Text(percent(value)).monospacedDigit().foregroundStyle(tint) }
                .font(.system(size: 11, weight: .medium))
            GeometryReader { geo in
                Capsule().fill(Ink.line).overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: geo.size.width * max(0, min(1, (value ?? 0) / 100)))
                }
            }.frame(height: 3)
        }
    }
}

struct FleetCard: View {
    let value: Summary
    let medium: Bool
    var now = Date()
    private var palette: MetricPalette { value.palette ?? .standard }

    var body: some View {
        VStack(alignment: .leading, spacing: medium ? 6 : 3) {
            if let node = value.focus {
                let stale = node.unavailable || (node.checked.map { now.timeIntervalSince($0) > 100 } ?? true)
                let offline = node.status == "离线"
                HStack(spacing: 6) {
                    Circle().fill(stale ? Ink.gold : (offline ? Ink.red : (node.status == "在线" ? Ink.mint : Ink.muted))).frame(width: 8, height: 8)
                    Text(node.name).font(.system(size: medium ? 19 : 16, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if medium && value.total > 0 { Text("\(value.online)/\(value.total) 在线").font(.caption2).foregroundStyle(Ink.muted) }
                }
                Text(node.hub + " · " + (stale ? "上次记录" : node.status)).font(.caption2).lineLimit(1).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
                if offline || node.unavailable {
                    HStack {
                        Image(systemName: node.unavailable ? "wifi.exclamationmark" : "xmark.circle")
                        Text(node.unavailable ? "Hub 连接异常" : "节点离线")
                    }.font(.headline).foregroundStyle(node.unavailable ? Ink.gold : Ink.red)
                } else if medium {
                    HStack(spacing: 14) {
                        big("CPU", node.cpu)
                        big("内存", node.memory)
                        big("磁盘", node.disk)
                    }
                } else {
                    Meter(name: "CPU", value: node.cpu, tint: palette.tint(node.cpu))
                    Meter(name: "内存", value: node.memory, tint: palette.tint(node.memory))
                    Meter(name: "磁盘", value: node.disk, tint: palette.tint(node.disk))
                }
                Spacer(minLength: 0)
                if let date = node.checked {
                    HStack(spacing: 3) { Image(systemName: "clock"); Text(date, style: .time) }
                        .font(.system(size: 9)).foregroundStyle(Ink.muted)
                }
            } else {
                Image(systemName: "waveform.path.ecg").foregroundStyle(Ink.mint)
                Spacer(minLength: 0)
                Text(value.missingDevice ?? (value.hubs == 0 ? "等待接入 Hub" : "暂无节点")).font(.headline)
                Text(value.missingDevice != nil ? "设备不可用，请重新选择设备" : (value.hubs == 0 ? "打开仪表盘添加 Beszel Hub" : "请查看 Hub 与节点状态"))
                    .font(.caption).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
            }
        }.foregroundStyle(.white)
    }

    private func big(_ name: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption2).foregroundStyle(Ink.muted)
            Text(percent(v)).font(.system(size: 23, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(palette.tint(v))
            GeometryReader { g in
                Capsule().fill(Ink.line).overlay(alignment: .leading) {
                    Capsule().fill(palette.tint(v)).frame(width: g.size.width * min(1, max(0, (v ?? 0) / 100)))
                }
            }.frame(height: 4)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
````
<!-- 文件结束 -->

### Sources/Shared/Models.swift

<!-- 文件 Sources/Shared/Models.swift 30fdc219d4205ea9207055372037f33a9c4398f5653ea85664271849e046314d -->
````swift
import Foundation
import Darwin

struct Metrics: Codable, Equatable {
    var cpu: Double?
    var mp: Double?
    var dp: Double?
    var bb: Double?
    var b: Double?
    var h: String?
    var k: String?
    var u: Double?
    var c: Int?
    var m: String?
}

struct Server: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let host: String?
    let status: String
    let info: Metrics?
    let updated: String?

    var statusName: String {
        switch status {
        case "up": return "在线"
        case "down": return "离线"
        case "paused": return "已暂停"
        case "pending": return "待连接"
        default: return "未知"
        }
    }
}

struct Hub: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let base: URL
    let account: String
}

struct HubState: Codable, Equatable {
    var nodes: [Server] = []
    var lastSuccess: Date?
    var issue: String?
}

struct Tile: Codable {
    var hub: String
    var name: String
    var status: String
    var cpu: Double?
    var memory: Double?
    var disk: Double?
    var checked: Date?
    var unavailable: Bool
}

struct NodeRef: Codable, Hashable {
    let hub: UUID
    let node: String
    var key: String { hub.uuidString + "/" + node }
}

struct DeviceSnapshot: Codable {
    let id: String
    let tile: Tile
}

struct RGB: Codable, Equatable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
}

struct MetricPalette: Codable, Equatable {
    var low = RGB(red: 77, green: 222, blue: 110)
    var middle = RGB(red: 255, green: 210, blue: 61)
    var high = RGB(red: 255, green: 92, blue: 85)
    static let standard = MetricPalette()

    func rgb(for value: Double?) -> RGB? {
        guard let value, value.isFinite else { return nil }
        if value > 60 { return high }
        if value > 20 { return middle }
        return low
    }
}

struct Summary: Codable {
    var hubs = 0
    var failed = 0
    var online = 0
    var offline = 0
    var total = 0
    var focus: Tile?
    var checked: Date?
    var devices: [DeviceSnapshot]?
    var missingDevice: String?
    var palette: MetricPalette?

    func selecting(_ id: String?, label: String? = nil) -> Summary {
        guard let id, id != "automatic" else { return self }
        var view = self
        view.focus = devices?.first { $0.id == id }?.tile
        if view.focus == nil { view.missingDevice = label ?? "所选设备" }
        return view
    }
}

enum SharedSnapshot {
    static let kind = "UbuntuPanelSummary"

    static func file() throws -> URL {
        // 小组件的沙盒主目录与登录用户不同；仅共享当前用户目录中的摘要文件。
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { throw PanelError("无法读取本机用户目录。") }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Library/Application Support/UbuntuPanelWidget", isDirectory: true)
            .appendingPathComponent("summary.json")
    }

    static func write(_ value: Summary) throws {
        let url = try file()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    static func read() -> Summary? {
        guard let url = try? file(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Summary.self, from: data)
    }
}

struct PanelError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func percent(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "—" }
    // 跨过阈值的细小变化也要在取整后的读数中体现。
    let rounded = String(format: "%.0f%%", value)
    if value > 20 && rounded == "20%" { return ">20%" }
    if value > 60 && rounded == "60%" { return ">60%" }
    return rounded
}

enum Span: String, CaseIterable, Identifiable {
    case hour = "1 小时", day = "24 小时", week = "7 天"
    var id: Self { self }
    var seconds: Double {
        switch self { case .hour: return 3600; case .day: return 86400; case .week: return 604800 }
    }
    var type: String {
        switch self { case .hour: return "1m"; case .day: return "20m"; case .week: return "120m" }
    }
    var interval: Double {
        switch self { case .hour: return 60; case .day: return 1200; case .week: return 7200 }
    }
}

struct HistoryRecord: Decodable {
    let created: String
    struct Values: Decodable {
        let cpu: Double?
        let mp: Double?
        let dp: Double?
    }
    let stats: Values?
}
````
<!-- 文件结束 -->

### Sources/Widget/PanelWidget.swift

<!-- 文件 Sources/Widget/PanelWidget.swift 4bf91fbcc9f3a9b09c87284f8053723606237e08ab6cdd36fcde361a852a9cd3 -->
````swift
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry { let date: Date; let value: Summary }

struct Feed: IntentTimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), value: Summary(hubs: 1, online: 1, total: 1,
            focus: Tile(hub: "Beszel", name: "Ubuntu", status: "在线", cpu: 24, memory: 48, disk: 30, checked: Date(), unavailable: false)))
    }
    func getSnapshot(for configuration: PanelDeviceIntent, in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), value: (SharedSnapshot.read() ?? Summary()).selecting(configuration.device?.identifier, label: configuration.device?.displayString)))
    }
    func getTimeline(for configuration: PanelDeviceIntent, in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let value = (SharedSnapshot.read() ?? Summary()).selecting(configuration.device?.identifier, label: configuration.device?.displayString)
        let next = now.addingTimeInterval(300)
        completion(Timeline(entries: [Entry(date: now, value: value), Entry(date: next, value: value)], policy: .after(next)))
    }
}

struct WidgetFace: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var body: some View {
        FleetCard(value: entry.value, medium: family == .systemMedium, now: entry.date)
            .containerBackground(for: .widget) { cardBackground(entry.value) }
            .widgetURL(URL(string: "ubuntupanel://dashboard"))
    }
}

@main struct PanelWidget: Widget {
    var body: some WidgetConfiguration {
        IntentConfiguration(kind: SharedSnapshot.kind, intent: PanelDeviceIntent.self, provider: Feed()) { WidgetFace(entry: $0) }
            .configurationDisplayName("Ubuntu 节点监控")
            .description("每张小组件可选择一台设备，或跟随仪表盘。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
````
<!-- 文件结束 -->

### Tests/APIContract.swift

<!-- 文件 Tests/APIContract.swift f82e5c185054d2cbf0d3423aa983a4e871a7f7554940cae26438a86cc5153bac -->
````swift
import Foundation

final class Fixture: URLProtocol, @unchecked Sendable {
    static var reached: [String] = []
    static var range = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let path = url.path
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        func param(_ key: String) -> String? { params.first { $0.name == key }?.value }
        precondition(url.host == "local.invalid" && path.hasPrefix("/monitor/api/collections/"))
        Self.reached.append(path)
        var status = 200, response = ""
        if path.hasSuffix("/auth-with-password") {
            precondition(request.httpMethod == "POST")
            response = #"{"token":"fixture-token"}"#
        } else if request.value(forHTTPHeaderField: "Authorization") != "fixture-token" {
            status = 401; response = "{}"
        } else if path.hasSuffix("/systems/records") {
            if param("page") == "1" {
                response = #"{"totalPages":2,"items":[{"id":"node1","name":"Server A","status":"up","info":{"cpu":23,"mp":61,"dp":34}}]}"#
            } else {
                response = #"{"totalPages":2,"items":[{"id":"node2","name":"Server B","status":"pending","info":null}]}"#
            }
        } else if path.hasSuffix("/system_stats/records") {
            precondition(param("filter")!.contains("system='node1'") && param("filter")!.contains("type='\(Self.range)'"))
            response = #"{"totalPages":1,"items":[{"created":"2026-12-08 12:00:00.000Z","stats":{"cpu":23,"mp":61,"dp":34}}]}"#
        } else { preconditionFailure("未知接口") }
        let reply = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(response.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct Checks {
    static func main() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Fixture.self]
        let base = try Beszel.address(" https://local.invalid/monitor/ ")
        precondition(base.path == "/monitor")
        for input in ["file:///tmp", "https://user:pw@example.com", "not-a-url"] {
            precondition((try? Beszel.address(input)) == nil)
        }
        let api = Beszel(base, session: URLSession(configuration: cfg))
        let token = try await api.login("example", "test")
        let nodes = try await api.systems(token)
        precondition(nodes.map(\.id) == ["node1", "node2"] && nodes[0].info?.mp == 61 && nodes[1].info == nil)
        for span in Span.allCases {
            Fixture.range = span.type
            let rows = try await api.history("node1", span, token: token)
            precondition(rows[0].stats?.dp == 34)
        }
        do { _ = try await api.systems("expired"); preconditionFailure("应拒绝过期令牌") }
        catch APIError.http(401) {}
        print("通过：登录、子路径、分页、空指标、三档历史查询与过期令牌。")
    }
}
````
<!-- 文件结束 -->

### Tests/ColorPreview.swift

<!-- 文件 Tests/ColorPreview.swift 6159c418e352c1ed36ee3665283fb209d8968c05fb34b3645376eb2887c9afc8 -->
````swift
import AppKit
import SwiftUI

@main struct PreviewRender {
    @MainActor static func main() throws {
        let now = Date()
        func tile(_ title: String, _ isUp: Bool, _ cpu: Double, _ mem: Double, _ disk: Double) -> Summary {
            Summary(hubs: 2, online: 3, offline: 1, total: 4, focus: Tile(hub: "OCI · Tokyo", name: title,
                status: isUp ? "在线" : "离线", cpu: cpu, memory: mem, disk: disk, checked: now, unavailable: false))
        }
        func card(_ s: Summary, _ medium: Bool) -> some View {
            FleetCard(value: s, medium: medium, now: now).padding(16)
                .frame(width: medium ? 352 : 170, height: 158).background(cardBackground(s))
                .clipShape(RoundedRectangle(cornerRadius: 19))
                .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Ink.line))
        }
        let board = VStack(spacing: 12) {
            card(tile("web-01", true, 23, 61, 34), true)
            HStack(spacing: 12) {
                card(tile("api-gateway", true, 41, 72, 58), false)
                card(tile("cache-01", false, 0, 0, 0), false)
            }
            card(tile("db-primary", true, 8, 44, 67), true)
        }.padding(19).background(LinearGradient(colors: [Color(red: 0.09, green: 0.18, blue: 0.29), Color(red: 0.16, green: 0.30, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing))
        let renderer = ImageRenderer(content: board.environment(\.locale, Locale(identifier: "zh_CN")).preferredColorScheme(.dark))
        renderer.scale = 2
        guard let img = renderer.cgImage else { throw PanelError("预览渲染失败。") }
        try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
````
<!-- 文件结束 -->

### Tests/DeviceSelection.swift

<!-- 文件 Tests/DeviceSelection.swift d09ece7aa97dabbc48e2efffc14b959831c60762d3b042abac1d700514d75821 -->
````swift
import Foundation
import Intents

@main struct DeviceSelectionTest {
    static func main() throws {
        let old = try JSONDecoder().decode(Summary.self, from: Data(#"{"hubs":1,"failed":0,"online":0,"offline":0,"total":0}"#.utf8))
        precondition(old.devices == nil)
        let a = Tile(hub: "Hub A", name: "Ubuntu", status: "在线", checked: Date(), unavailable: false)
        let b = Tile(hub: "Hub B", name: "Ubuntu", status: "离线", checked: Date(), unavailable: false)
        let ref1 = NodeRef(hub: UUID(), node: "1"), ref2 = NodeRef(hub: UUID(), node: "1")
        let summary = Summary(focus: a, devices: [.init(id: ref1.key, tile: a), .init(id: ref2.key, tile: b)])
        let first = PanelDeviceIntent(), second = PanelDeviceIntent()
        first.device = PanelDeviceChoice(identifier: ref1.key, display: a.name)
        second.device = PanelDeviceChoice(identifier: ref2.key, display: b.name)
        precondition(summary.selecting(first.device?.identifier).focus?.hub == a.hub)
        precondition(summary.selecting(second.device?.identifier).focus?.hub == b.hub)
        precondition(summary.selecting("automatic").focus?.hub == a.hub)
        precondition(summary.selecting("removed").missingDevice != nil && summary.selecting("removed").focus == nil)
        print("通过：两张小组件独立保存同名设备、缺失设备状态、自动模式和旧版摘要。")
    }
}
````
<!-- 文件结束 -->

### Tests/MetricPalette.swift

<!-- 文件 Tests/MetricPalette.swift 916eed2c88ae0182662dfc5c0961c3c5031f42a434ee2808f7328c13610e64fb -->
````swift
import Foundation

@main struct PaletteCheck {
    static func main() throws {
        let custom = MetricPalette(low: RGB(red: 1, green: 2, blue: 3),
            middle: RGB(red: 80, green: 90, blue: 100), high: RGB(red: 160, green: 170, blue: 180))
        for palette in [MetricPalette.standard, custom] {
            for n in [0.0, 19.99, 20] { precondition(palette.rgb(for: n) == palette.low) }
            for n in [20.0001, 40, 60] { precondition(palette.rgb(for: n) == palette.middle) }
            for n in [60.0001, 100] { precondition(palette.rgb(for: n) == palette.high) }
            precondition(palette.rgb(for: nil) == nil && palette.rgb(for: .nan) == nil)
        }
        precondition(percent(20.1) == ">20%" && percent(60.1) == ">60%")
        let saved = try JSONEncoder().encode(Summary(palette: custom))
        let restored = try JSONDecoder().decode(Summary.self, from: saved)
        precondition(restored.selecting("test").palette == custom)
        let legacy = try JSONDecoder().decode(Summary.self, from: Data(#"{"hubs":0,"total":0,"failed":0,"online":0,"offline":0}"#.utf8))
        precondition((legacy.palette ?? .standard) == .standard)
        print("通过：阈值边界、无读数、自选颜色、快照传递和旧版兼容。")
    }
}
````
<!-- 文件结束 -->

### README.md

<!-- 文件 README.md 830ea886a0357844cc5d8283a3753badaa56ee50a6cf9668d04cd7d1893af199 -->
````markdown
# Ubuntu Panel

适用于 macOS 14 及以上的原生 Beszel 监控应用。支持多个 Hub、菜单栏、桌面实时卡片、系统小组件和历史图表。通用构建支持 Apple 芯片和 Intel。

[使用与换机指南](使用与换机指南.md) 包含三台设备同屏、独立配置系统小组件、设备排序和换机步骤。

## 连接 Hub

1. 打开「应用程序」里的 Ubuntu Panel。在仪表盘输入 Hub 地址、Beszel 登录邮箱和密码。使用反向代理时，保留地址中的路径前缀。
2. 点击「连接 Hub」。仪表盘会列出该账号有权限查看的全部节点。「添加 Hub」可接入其他区域或账号。
3. 点击节点卡片查看 CPU、内存和磁盘历史。可切换最近 1 小时、24 小时或 7 天。长时间缺少采样时，曲线会断开。
4. 点击「置顶到小组件」选择跟随仪表盘的默认节点。每张系统小组件还可在桌面独立选择设备。没有置顶时，卡片优先显示已确认离线的节点。

## 桌面、菜单栏和告警

- **桌面实时卡片**　在仪表盘左下角或菜单栏中将「桌面实时卡片」设为小号、中号或「展示全部设备」。卡片可拖动，尺寸和位置会记住。Mac 唤醒且应用运行时，应用每 30 秒轮询各个 Hub。新采样出现的速度取决于 Beszel 自身的采集周期。
- **系统小组件**　右键桌面选择「编辑小组件」，搜索 Ubuntu Panel，选择小号或中号。WidgetKit 从本机摘要读取数据，按 macOS 分配的刷新时间绘制。小组件显示最近同步时间。
- **菜单栏**　关闭仪表盘窗口后，应用继续运行。通过菜单栏的波形图标可查看监控、切换桌面卡片、重新打开仪表盘或退出。退出应用后采集和告警停止。
- **告警**　打开「节点掉线通知」并允许系统通知。当 Hub 报告某个原先在线的节点变为离线，发送一次本机通知。Hub 连接失败时显示连接异常和最近成功的数据。Mac 睡眠期间无法采集。
- **指标配色**　CPU、内存和磁盘默认在 20% 及以下显示绿色，超过 20% 至 60% 显示黄色，超过 60% 显示红色。在仪表盘左侧「指标配色」可修改三档颜色。

## 数据

应用使用普通用户的 PocketBase 密码登录接口，直接读取所填 Hub 的 systems 与 system_stats 集合。密码保存在 macOS 钥匙串，令牌只放在进程内存里。请求拒绝重定向，请填写能够直接访问的最终地址。HTTPS 使用系统证书验证；HTTP 地址会在登录页显示明文传输提示。

本机偏好设置保存 Hub 配置和最近节点结果。系统小组件使用当前用户专属目录 ~/Library/Application Support/UbuntuPanelWidget/summary.json，只读访问节点显示摘要。应用没有云中转、分析服务或远程字体。

## 构建与验证

在项目根目录运行下列命令。需要本机已有的 Swift、macOS SDK 和命令行开发工具。

```zsh
./Scripts/build.zsh
open "Build/Ubuntu Panel.app"
```

构建脚本将 WidgetKit 扩展嵌入应用并进行本机签名。PANEL_SIGN_IDENTITY 可指定已有的代码签名身份。

```zsh
xcrun swiftc -parse-as-library -swift-version 5 Sources/Shared/Models.swift Sources/App/API.swift Tests/APIContract.swift -o Build/APIContract
Build/APIContract
```

接口测试使用本地模拟响应。配色预览由真实卡片视图和示例节点数据生成，见 Build/配色预览.png。
````
<!-- 文件结束 -->

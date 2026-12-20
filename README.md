# Ubuntu Panel

适用于 macOS 14 及以上的原生 Beszel 监控应用。支持多个 Hub、菜单栏、桌面实时卡片、系统小组件和历史图表。通用构建支持 Apple 芯片和 Intel。

[使用与换机指南](使用与换机指南.md) 包含三台设备同屏、独立配置系统小组件、设备排序和换机步骤。

## 界面预览

桌面实时卡片可同时展示多台 OCI 节点的 CPU、内存和磁盘使用率；点击菜单栏应用图标可查看前四台节点的 CPU 与内存读数。

![Ubuntu Panel 桌面三节点监控卡片](Screenshots/desktop-dashboard.png)

旧版菜单栏读数预览（1.4）

![Ubuntu Panel 旧版菜单栏监控读数](Screenshots/menu-bar.png)

## 连接 Hub

1. 打开「应用程序」里的 Ubuntu Panel。在仪表盘输入 Hub 地址、Beszel 登录邮箱和密码。使用反向代理时，保留地址中的路径前缀。
2. 点击「连接 Hub」。仪表盘会列出该账号有权限查看的全部节点。「添加 Hub」可接入其他区域或账号。
3. 点击节点卡片查看 CPU、内存和磁盘历史。可切换最近 1 小时、24 小时或 7 天。长时间缺少采样时，曲线会断开。
4. 点击「置顶到小组件」选择跟随仪表盘的默认节点。每张系统小组件还可在桌面独立选择设备。没有置顶时，卡片优先显示已确认离线的节点。

## 桌面、菜单栏和告警

- **桌面实时卡片**　在仪表盘左下角或菜单栏中将「桌面实时卡片」设为小号、中号或「展示全部设备」。卡片可拖动，尺寸和位置会记住。Mac 唤醒且应用运行时，应用每 30 秒轮询各个 Hub。新采样出现的速度取决于 Beszel 自身的采集周期。
- **系统小组件**　右键桌面选择「编辑小组件」，搜索 Ubuntu Panel，选择小号或中号。WidgetKit 从本机摘要读取数据，按 macOS 分配的刷新时间绘制。小组件显示最近同步时间。
- **菜单栏**　应用常驻顶部菜单栏，不在程序坞显示。关闭仪表盘窗口或按 Command-Q 后，应用继续运行。顶部仅显示应用图标，左键点击可查看前四台设备的 CPU 和内存。右键顶部图标选择「完全退出」会停止本机采集和告警。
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

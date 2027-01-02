# BuickLink / CarVista 静态分析记录

更新时间：2027-01-02

## 1. 已检查的输入文件

- `别克车机助手v1.0.33.apk`
- `别克车机助手v1.0.33(1).apk`
- `DNS劫持安装器.rar`
- `BuickLink_iOS_源码第三版.zip`

两份 v1.0.33 APK 的 SHA-256 相同：
`3a9c3732c7bdc9b64c6b239add773f03ec96cc52573f28ee89aa4802291c4b15`。

本记录基于静态文件结构、DEX 字符串和归档中可见模块字符串；没有在车辆上运行未知程序，也没有尝试登录第三方服务或调用受保护接口。

## 2. CarVista Phone Helper APK

### 2.1 组件线索

APK 内可见以下 Java 类/组件线索：

- `AdbClient`、`AdbPairingClient`、`AdbMdns`、`AdbProtocol`
- `PairCodeReceiver`、`PairingContext`
- `ShellBridge`、`ShellMain`
- `LocalBootstrapServer`、`BootstrapRepository`
- `LicenseManager`、`DeviceKey`

同时包含原生库：

- `lib/arm64-v8a/libadb.so`
- `lib/arm64-v8a/libhev-socks5-tunnel.so`
- 对应 x86_64 版本

可见 Shell 启动命令线索：
`app_process /system/bin --nice-name=cvshell com.carvista.phonehelper.shell.ShellMain`

这表明它不是简单的 HTTP 文件下载器，而是把 ADB 配对、ADB 通信、车机端 Shell 辅助进程和隧道能力组合在一起。

### 2.2 可见网络路径与域名

APK 字符串中可见的服务域名：

- `scene.vapps.sgmlink.com`
- `carplayv2.dokor.cn`

与设备配对/授权/安装资源有关的路径线索：

- `/v1/store/pair`
- `/v1/store/self`
- `/v1/vox-license/bootstrap-ticket`
- `/v1/vox-license/bootstrap?ticket=`
- `/v1/vox-license/register-device`
- `/v1/vox-license/activate`
- `/v1/vox-license/checkin`
- `/v1/vox-license/order`
- `/v1/vox-license/plans`
- `/v1/vox-license/sign`
- `/scene-app/scene-plugin.zip`
- `/scene-app/vox-app.apk`
- `/scene-app/scene/v4/apk/latest`
- `/scene-app/vox-install.json`

这些是静态字符串证据，不代表所有路径都在当前版本/当前地区可访问，也不代表可绕过服务端授权。

### 2.3 ADB 技术判断

APK 中出现 Shizuku ADB 组件类名、配对码接收器、ADB mDNS 类和 Conscrypt 的 SPAKE2+ TLS 支持符号。合理的实现路线是：

1. 在 iPhone 侧发现标准 ADB TLS 配对/连接服务；
2. 实现或移植 ADB TLS 配对握手；
3. 建立经过用户明确授权的 ADB 连接；
4. 再验证 Shell 通道及设备端能力；
5. 最后才讨论文件分发或仪表相关命令。

仅发现服务或打开 TCP 端口，不等于已配对，也不等于有 Shell 权限。BuickLink 当前只完成第 1 项的 mDNS 发现界面；第 2 至第 5 项仍未完成。

## 3. DNS 劫持安装器

### 3.1 严重证书密钥风险

对 `module_hijack.bin` 中的 PEM 材料做了本地静态校验：

- 找到一把 EC 私钥；没有复制或导出私钥内容。
- 该私钥的公钥与归档内的 `EM OV TLS CA - G3C` CA 证书匹配。
- 证书 SHA-256 指纹为 `CB6E15165AC802E9B3F993F16C25D41F4E81C21EBDE71AE1B012AC00BF9C7C3F`；同一密钥的交叉签名证书指纹为 `7485B51C0ED192878FA1D2F948FB529AE1842CC5086C4B67F7BE5B2039DE9489`。
- 本地验证显示其中一张中间 CA 证书的签名可由随附的 emSign 根链证书验证。

公开安全通告已将 EM OV TLS CA - G3C 列入 eMudhra 受影响/被撤销的中间 CA 证书清单。安装器内嵌其匹配私钥属于严重安全风险，可能被用于签发冒充网站的 TLS 证书。

**处理结论：不要运行、分发或复用该 DNS 劫持安装器；BuickLink 不会包含这些 PEM 私钥/证书，也不会实现 HTTPS 中间人伪装。** 只保留不解密 TLS 的用户授权 ADB TCP 转发方案。


归档中可见模块线索：

- 核心网关模块：DNS/HTTP/HTTPS 监听和文件服务线程；
- HTTP 规则处理模块：根据下载 URL 识别 APK 目标并替换载荷；
- APK 包装模块：校验 APK ZIP 结构、读取二进制 AndroidManifest 中的 package 字段，并重打包/替换；
- GUI 模块：Windows 热点/网卡选择、端口占用检测、防火墙规则、日志和 APK 拖放界面。

可见监听端口为 DNS 53、HTTP 80、HTTPS 443、文件服务 8080；HTTPS 代码字符串包含 ClientHello/SNI/MITM 相关线索。可见规则文件写明：URL 中包含 `.apk` 的请求走替换载荷，其余请求记录并转发。

该方案依赖 Windows 热点/网卡路由与车机网络流量重定向，和 iOS 普通 App 的权限模型不同。BuickLink 不应复制透明 HTTPS 中间人拦截或伪造商店响应。可保留的安全思路是：由用户主动选择 APK、在本地受控服务上分发、记录请求和校验文件哈希。

## 4. 已提交的 BuickLink 改造

### 4.1 ADB 原生连接桥

已引入开源 Kotlin Multiplatform ADB 客户端 Kadb 2.2.0（Apache-2.0），其项目文档列明 iOS arm64 支持无线配对、ADB Shell、文件传输和 APK 安装。BuickLink 通过独立的 `ADBBridge` framework 调用该库，而不是自行重写 SPAKE2+ / TLS 握手。

当前桥接层提供：
- 标准 ADB mDNS 服务发现，包含配对端口和连接端口；
- 用户输入车机显示的 6 位配对码，执行标准 ADB 无线配对；
- 连接成功后读取型号、Android 版本和 SDK 版本（只读）；
- 用户明确确认后，将已选择的 APK 通过 ADB install 命令安装到车机。

注意：Kadb 默认主机身份存储是内存型；在完成 iOS Keychain 持久化之前，应用重启后可能需要重新配对。安装成功与否仍由车机 Android 包管理器和系统策略决定。


- 修复 iOS 文件选择流程：用系统 Files picker 选择通用文件，再校验扩展名为 APK。
- 保留 APK 文件名、大小和 SHA-256 展示。
- 改进本地 HTTP 下载服务状态、随机令牌、GET/HEAD、Range 分段下载和请求日志。
- 新增 ADB TLS mDNS 服务发现：扫描 `_adb-tls-pairing._tcp` 和 `_adb-tls-connect._tcp`。
- 在 Info.plist 中声明本地网络说明和 Bonjour 服务类型。
- 保留仪表主题预览；目前没有已验证的 HF3 仪表控制协议。

## 5. 下一阶段的工程工作

### Windows 热点网络桥接

当前已加入 Windows 10 TCP 双端口转发工具，供“iPhone 热点 → Windows 笔记本 → 车机热点”的网络结构使用。因为车机位于笔记本下游 NAT 网段，iPhone 的 mDNS 广播通常不能直接穿透到车机；工具让笔记本在 iPhone 可访问的网卡 IP 上监听两个端口，并把原始 TCP 字节流分别转发到车机的 ADB 配对端口和连接端口。TLS/ADB 内容不被解密或改写。

iPhone BuickLink 同时增加手动 IP/端口入口，配合 Windows 转发工具即可避开 mDNS 跨网段限制。

### ADB 连接
- 从可靠、可审计的 ADB 实现移植 TLS 配对协议，重点核实 SPAKE2+、证书/密钥生命周期和 ADB packet framing。
- iOS Keychain 保存用户授权密钥；提供明确的配对/解除配对操作。
- 连接成功后先只读验证设备属性和已安装包列表，不自动执行安装或修改系统设置。

### CarVista 安装机制
- 继续梳理 Helper 的本地 bootstrap server、设备注册和安装资源清单。
- 不复用第三方账号票据、设备令牌或证书私钥；不伪造服务端授权。
- 通过用户可访问的公开资源或用户自有测试环境验证安装包兼容性。

### 仪表控制
- 先从车机公开/可访问的状态接口和原厂模式切换机制入手。
- 不向仪表发送未经验证的 CAN/车辆控制命令。
- 需要实车记录：车机/仪表软件版本、服务发现结果、可见端口、用户主动切换模式时的合法日志。

## 6. 当前状态

- APK / 安装器静态分析：已完成初步线索整理。
- iOS APK 文件选择与局域网传输：已改源码，待 CI 编译及真机验证。
- ADB mDNS 发现、ADB TLS 配对、只读 Shell 诊断及用户确认后的 APK 安装：已接入源码，待 CI 编译及车机实测。
- Windows 双端口 TCP 桥：已加入源码和独立 Windows EXE 构建工作流，待构建产物验证。
- CarVista bootstrap / 设备注册服务：已定位静态接口线索，尚未接入；不会复用第三方授权票据。
- HF3 仪表真实控制：未完成，仍需协议/实车证据。

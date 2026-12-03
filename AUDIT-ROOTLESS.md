# 3DAppVersionSpoofer：审计与 Rootless 验证

基线：`0xkuj/3DAppVersionSpoofer` 的 `main`，`0e0c0de`。目标：iPhone16,2，iOS 17.2.1，Dopamine Rootless。保留 `com.0xkuj.3dappversionspoofer`、作者和版本 `2.0.3`。仅用于受控的本地兼容性验证；不修改应用文件、安装元数据或系统版本。

## 审计与修订

| 位置 | 上游问题 | 当前实现 |
| --- | --- | --- |
| `Tweak.x`、`Tweak.h` | 应用版本只拦 `infoDictionary`；按进程名和 URL 子串匹配，实验分支可改到其他 bundle；缺少 plist 类型与空值保护，部分路径调用原实现两次 | `Tweak.x` 仅调用共享入口。`AVSTweak.m` 在启动时核对 `APPL`、主 `.app` 和完整 bundle ID；仅为配置应用安装 Hook。`infoDictionary`、`objectForInfoDictionaryKey:`、`CFBundleGetValueForInfoDictionaryKey` 仅覆盖 `CFBundleShortVersionString`，且要求对象分别与 `NSBundle.mainBundle` / `CFBundleGetMainBundle()` 同一实例；其他 key 和对象走原实现。CF Get 返回启动后不变的进程期字符串，保持借用对象的生命周期。 |
| iOS 版本字段 | `UIDevice.systemVersion` 按进程名读取且忽略总开关 | 仅在所配置的主应用进程中替换 `UIDevice.systemVersion`；不覆盖 `NSProcessInfo`、`sysctl` 或内核版本。不修改 `CFBundleVersion`。 |
| SpringBoard 菜单 | 长按用粗略图标类别筛选、旧 `keyWindow`、告警自定义约束；未核实 selector 签名或应用元数据；持有旧快照写回会丢数据 | 限 SpringBoard；安装前检查类、元类和参数/返回类型；移除重复的本插件项，透传其他项。激活时核对真实 `.app` 元数据和 ID；使用图标所属前台 `UIWindowScene` 的 key window，找不到可用 presenter 就不呈现。纯文本菜单项，不再加载自定义图标；私有 ABI、Home Screen 场景和菜单调用时序仍需实测。 |
| `3dappversionspooferprefs/` | 混用不同格式与读写路径，依赖可为空的执行名；编辑基于行标题；按旧格式重置不能可靠清除两个字段；全局重置调用 `killall` | 保留 PreferenceLoader、AltList 和逐应用页；用明确的行 key，Settings 与长按共用配置模块。两个字段独立，清空其中之一不影响另一个；逐应用恢复清除两项。全局恢复写入空的规范配置并恢复开关，不删除旧文件或自动 respring。 |
| `Makefile`、`control` | 两个不同旧 SDK 目标、Rootless 默认配置缺失、包架构是 `iphoneos-arm`，运行依赖不全 | Theos 固定 Rootless scheme、iOS 16.0 起、`arm64 arm64e`；包为 `iphoneos-arm64`，声明 `mobilesubstrate`、PreferenceLoader 和 AltList。Apelin 使用自己声明的工作区脚本，链接两个架构、签名、打包。 |

### 为什么不加 NSDictionary 文件 Hook

不覆盖 `dictionaryWithContentsOfFile:`、URL 版本或其初始化/带 error 变体。即便把比较限定到主包的实际 `Info.plist`，也必须严格处理规范化路径、file URL 以及错误语义；而全局拦截可能影响任何依赖该元数据的进程内组件，还无法覆盖其他 plist 读取入口。当前产品只支持上述三个 bundle API。直接从磁盘读 `Info.plist`、使用 `CFBundleGetInfoDictionary`、读取预缓存值或查询远端，不承诺返回修改值。

### 配置、兼容和沙盒

- Rootless 的唯一读写源为 `/var/jb/var/mobile/Library/Preferences/com.0xkuj.3dappversionspoofer.plist`。这台 iPhone 上对两个目录执行 `stat` 已确认它与 `/var/mobile/Library/Preferences` 的设备号和 inode 都不同；当时两个位置均无旧配置文件。因此实测的是目录区别与内存迁移用例，未在生产文件上做迁移。shell 能访问目录不代表应用沙盒能访问。
- Settings 或 SpringBoard 只有在 Rootless 文件返回 `ENOENT` 时才可读取同名系统旧文件；任一编辑写入规范快照后，Rootless 文件成为权威。应用没有系统路径回退。若只有系统旧文件，先在面板保存一次，再重启应用。全局恢复写出规范空记录，旧文件不会再次覆盖配置。
- 兼容顶层 bundle ID→版本字符串和执行名→字典（必须有合法、明确的 `appBundle`）。同一 ID 的多个旧执行名记录有歧义，忽略这些记录；非空的旧直接版本优先于同一 ID 字典的应用版本。忽略 `ExperimentalSpoof`，不迁移其跨 bundle 行为。数字/数组等错类型不作版本；输入允许点分数字，逗号转点，空白或 `0` 代表默认。
- 写侧对整个读改写持有非阻塞侧锁，原子替换二进制 plist，成功后发 Darwin 通知。SpringBoard 在后台队列加载快照；应用每次启动只尝试一次 `open/read`，不用跨域 CFPreferences，也不在 Hook 中访问文件。不可读、损坏或无配置时保留原值；权限或解析失败走统一日志。无需 `chmod`、绕过沙盒、增添 entitlement、注入 cfprefsd 或开启全局权限。**如果目标应用不能读取该文件，它就不会覆盖任何版本；必须在该应用的沙盒内验证。**

## macOS / Linux：Theos Rootless

在桌面主机执行。Apelin 手机端没有 Theos，不安装。macOS 使用 Xcode/CLT 与 [Theos 官方安装指南](https://theos.dev/docs/installation-macos)；Linux 使用 [官方 Linux 安装指南](https://theos.dev/docs/installation-linux)配置 Darwin/iOS 交叉工具链、GNU Make、ldid 和打包命令。两者都要有带 Rootless 链接支持的当前 Theos、可编译现代 arm64e 的 Apple 兼容 Clang，以及具备 UIKit、CoreFoundation、Preferences 链接桩的 iPhoneOS SDK（建议固定 17.2；若安装其他 SDK，替换下列 `17.2`）。只装发行版自带的 Clang 不等于配置好 iOS 交叉工具链。

- **Linux 的 arm64e 限制：** [Theos 官方 Rootless 文档](https://theos.dev/docs/rootless)指出普通 Linux 工具链不直接支持现代 arm64e ABI。没有经验证的现代 ABI 工具链时，请从 Linux 把同一源码交给 macOS/Xcode 主机或虚拟机，或者使用本仓库的 Apelin 工作区构建；不要把仅 arm64 或旧 ABI 的产物作为本任务的双架构验收包，也不要安装全局 `oldabi` 作为默认方案。

1. 确认 `THEOS` 指向实际 Theos 根目录。获取 [AltList 官方开发文件](https://github.com/opa334/AltList) 并查看其 `install_to_theos.sh`，按官方方式安装匹配 Rootless 的 AltList 头文件和链接桩。`AltList.framework` 的链接标识应为 `@rpath/AltList.framework/AltList` 或兼容的 Rootless 解析方式；不要混入 Rootful 构建的绝对路径。手机需安装支持 Rootless 的 AltList、PreferenceLoader 与 ElleKit（`mobilesubstrate` 提供者）。
2. 在本次改动的项目根目录执行：

   ```sh
   export THEOS="$HOME/theos"  # 按实际安装位置调整
   make clean
   make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless \
     TARGET=iphone:clang:17.2:16.0 ARCHS="arm64 arm64e"
   ```

3. 只检查**这次**生成的 `packages/` 产物，不要用上游预置的同名历史包。用 `dpkg-deb -f "$DEB" Package Version Architecture Depends` 验证 `com.0xkuj.3dappversionspoofer`、`2.0.3`、`iphoneos-arm64` 和依赖；用 `dpkg-deb -c "$DEB"` 核对 `/var/jb/Library/MobileSubstrate/DynamicLibraries/`、`/var/jb/Library/PreferenceBundles/`、`/var/jb/Library/PreferenceLoader/Preferences/`。将包解到临时目录，用 `lipo -archs`（Linux 可用相应交叉工具或 `llvm-lipo`）分别检查 dylib 和 PreferenceBundle 可执行文件的 `arm64 arm64e`；用 Mach-O 工具核对载入路径。包架构 `iphoneos-arm64` 与二进制同时含两个 slice 不冲突。macOS/Linux 构建未在本次会话实际运行。
4. 用 Rootless 设备的包管理器安装本次构建。因为同 ID、同版本可能已安装，确认安装的是新产物，不可用重命名 ID 规避冲突。安装后 respring；Settings 和测试应用均需退出再开启。

### GitHub Actions

`.github/workflows/rootless.yml` 在 macOS runner 使用固定的 Theos、iOS 16.5 SDK 与 AltList 源码，构建并检查包架构和两个 Mach-O 文件的切片。推送 `main` 或手动触发后，在 Actions 运行页的 Artifacts 下载 `theos-rootless-iphoneos-arm64`。若 fork 的 Actions 被禁用，先在 fork 的 Actions 页面启用。CI 包独立于 Apelin 真机构建，只作测试产物，不创建 GitHub Release。

### 简体中文

长按菜单与 Settings 分别从自己的资源包加载 `zh-Hans.lproj/AVS.strings`；其他语言或缺少词条时回退到英文。不使用 SpringBoard 的主 bundle 来找翻译。切换首选语言后，重新启动 SpringBoard 和 Settings 再检查菜单、详情、输入提示和恢复默认。

### 自动配置与本地化测试

`Tests/ConfigTests.m` 没有读写真实偏好，只测版本/ID 类型检查、两种旧格式、歧义、适用范围和单字段规范化。本机已在 iOS 17.2.1 用签名的 arm64 测试程序运行通过。也可在 macOS 下执行：

```sh
work="$(mktemp -d)"
clang -fobjc-arc -Wall -Wextra -framework Foundation \
  Tests/ConfigTests.m Shared/AVSConfig.m -o "$work/config-tests"
"$work/config-tests"
```

### 真机验收（尚未执行）

1. **长按**：从 Home Screen 长按一个自有测试 App。检查其他快捷项仍在、该项只出现一次，文件夹/小组件不出现。打开双字段编辑器，分别测试只填应用版本、只填 iOS 版本、填写两项、清空其中一项、恢复默认和取消。检查关闭菜单开关后新展开的菜单、总开关和全局恢复。若菜单不存在，先检查 SpringBoard 日志里的 selector 匹配/失败和配置读失败；若菜单能点但没弹窗，再检查元数据匹配与 presenter 日志。
2. **Settings / AltList**：打开 Settings → 3DAppVersionSpoofer → Applications，检查列表、搜索、详情与两个字段。保存一项，重新打开长按编辑器确认一致；反向修改也一样。逐应用恢复只清当前应用；全局恢复清全部。确认输入无效时未写盘，错误提示可见。
3. **主包三个入口**：在自己的普通沙盒测试 App 中，用 `NSBundle.mainBundle` 分别调用 `infoDictionary[@"CFBundleShortVersionString"]` 和 `objectForInfoDictionaryKey:`，并以 `CFBundleGetMainBundle()` 调 `CFBundleGetValueForInfoDictionaryKey`。启动前记录原值，设置例如 `99.1.2` 后终止并重开，三项应一致为 `99.1.2`。比较 `UIDevice.currentDevice.systemVersion` 的单独覆盖和独立恢复。冷启动监听 `com.0xkuj.3dappversionspoofer`：`ApelinLoaded` 只证明注入；`Configured` 证明该进程接受配置；实际 API 返回值才证明 Hook 生效。配过但值不变时，先确认文件确实成功写入，以及应用沙盒是否能读取；没有把权限失败当作已解决。
4. **隔离与失败回退**：同一进程读取另一个实际 framework / 资源 bundle 的 ObjC 与 CF 版本，须与基线相同；另一个未配置 App、插件总开关关闭和无配置时也不变。直接读主 `Info.plist`、`CFBundleVersion`、其他 key 均不变。用测试环境的损坏或不可读配置重复启动，确认不崩溃、保留原值并检查日志。不要用 `chmod` 模拟修复或修改系统配置。

本次已完成：Apelin Rootless 双架构构建并安装，SpringBoard respring 后记录到该构建的加载标记。未切前台操作菜单或 Settings，也未运行测试 App 验证三个 Hook 与沙盒可达性。RootHide 仅通过 Apelin 工作区编译与打包检查，未安装或验收。

# CourseMate

CourseMate 是一个面向 iPhone、Apple Watch 和 Widget 的课程表管理 App。当前版本为 1.1.0（构建号 3），支持 iOS 17 和 watchOS 10 及以上版本。项目使用 Swift、SwiftUI、WidgetKit、WatchConnectivity、UserNotifications 和 EventKit 编写，目标是把课程、补课/停课、考试、作业、提醒和手表同步放在一个轻量的本地课表工具里。

## 当前功能

- 周课表按实际日期显示课程、额外加课和事件，支持捏合缩放，表头和时间轴固定。并排空间不足时，点开组合卡片可选择其中一项。点击补课只编辑当次安排。
- 课程按学期管理，可设置教师、颜色、可见性和多个授课时间。各次授课可单独指定地点。使用内置提示词整理课表后，可预览并导入 CSV。导入时核对时长并提示重复项。
- 考试、作业等事件可关联课程，设置为时间点或时间段。支持标记完成、恢复未完成、隐藏已完成事件。课程和事件编辑器会保存未完成的草稿。
- 删除课程时可保留考试和作业并解除关联，也可明确选择连同事件一起删除。删除后可在下一次修改前撤销。
- 设置支持中英文界面、课表可见时段、周末显示、每屏天数、考试周显示规则和卡片密度。
- 本地通知支持课程和事件提醒，可设置提醒范围、刷新频率、安静时段、提前时间及学期过滤。开启日历同步后，可将课程和事件写入系统日历，也可移除已同步的项目。
- iOS 小组件提供小号和中号布局，可显示最近的课程、事件或两者中最早的一项。支持限制为当日、调整持续项目切换时间和时间点事件保留时长。
- Apple Watch App 激活时请求最新课表，接收更新后刷新手表小组件。项目包含 iPhone 和 Watch 图标、显示名配置、隐私说明与非豁免加密声明。

## 项目结构

```text
CourseMateApp/                iPhone App，包含课表、课程管理、事件管理、设置、通知和系统日历同步
CourseWidget/                 iOS WidgetKit 小组件
WatchCourseMateApp/           watchOS App，同步并展示课程表数据
WatchCourseWidget/            watchOS WidgetKit 小组件
SharedCourseKit/              共享数据模型、存储和排课计算逻辑
Config/                       版本、签名变量、Info.plist 与 entitlements 配置
Scripts/                      本地签名配置及升级核对工具
Assets.xcassets/              App 图标资源，分别位于 iPhone App 与 Watch App target 内
project.yml                   XcodeGen 工程规格
```

## 升级和备份

1.0.1（2）加入了旧课表保护和备份功能。1.1.0（3）包含这些功能，旧版可以直接升级。安装前建议先用访达给 iPhone 做一次加密本地备份。请保留旧 App，确认签名与共享组匹配后通过原安装渠道覆盖更新。

- 启动时沿用 `course.catalog.v1`，正常升级保留原始数据、学期和本机草稿。首次读取成功后在本机保存独立快照，未编辑时不改写原课表。
- 如果升级后跳到「数据与备份」，先检查旧安装来源、共享组和备份。找不到课表时不要急着新建学期。读不到数据时，App 暂停自动写入和外部同步。遇到损坏的课表，可先导出原始数据留作修复。
- 在「设置 → 数据与备份 → 课程导入」选择目标学期，导入 CSV 文件或粘贴包含表头的 CSV 内容。预览确认后，只会追加该学期的新课程。需要把课表截图或 PDF 转成 CSV 时，可在同一处复制课程提取提示词。
- 在「数据与备份」还可导出完整课表，或选择 JSON 备份文件和本机快照预览后恢复。恢复会替换所有学期，并事先保存当前内容。每次常规保存会保留上次保存前的版本。
- 完整备份文件包含各学期、课程、停补课、事件、校历和可迁移设置。草稿、系统授权和日历内部标识留在原机。导出文件带完整性校验，**未经加密**，请妥善保管。卸载 App 会删除应用内的本机快照。Xcode 归档只包含程序和构建资料，无法代替用户课表备份。

## 数据与同步

App 内课程表数据由 `SharedCourseKit` 的模型表示，并通过 App Group `UserDefaults` 在同一设备上的 App 与 Widget 之间共享。

iPhone 和 Apple Watch 各自维护本机 App Group，跨设备同步使用 WatchConnectivity。

- iPhone App 保存课程表后，会更新 iPhone 侧 App Group，并通过 `WCSession` 向 Apple Watch 发送带版本号的最新快照。
- Watch App 启动或激活后会请求最新课程表，写入 Watch 侧 App Group，并刷新 Watch Widget timeline。
- WidgetKit 不会实时常驻刷新，当前实现会在数据变化后触发 timeline reload，并按下一节课/事件时间安排后续刷新。
- 编辑草稿保存在本机 `UserDefaults`，只用于恢复未完成的课程或事件编辑内容。

## 构建注意事项

iPhone target 会嵌入 Watch App target。用命令行构建 iPhone App 时，建议选择一个已经和 Apple Watch 模拟器配对的 iPhone 模拟器，否则 Xcode 可能无法完整处理 Watch companion 关系。

用以下命令查看可用配对。

```bash
xcrun simctl list pairs
```

然后把 iPhone 设备的 UUID 填到构建命令里的 `<PAIRED_IPHONE_SIMULATOR_ID>`。

## 权限说明

App Group 用于同一设备上的课表共享，WatchConnectivity 用于手机与手表间的同步。开启本地提醒时需要通知权限，开启日历同步时需要日历完整访问权限。详情见 [隐私说明](PRIVACY.md)。

## 旧版安装身份核对

`Config/Build.xcconfig` 只包含示例标识和版本号。真机使用本机专用的 `Config/Local.xcconfig`，模拟器使用独立的测试标识和共享组。不要把个人签名信息直接写进工程模板、源码、授权文件或公开文档。

首次配置前，将安装了旧版的 iPhone 连接到 Mac，解锁并等待 Xcode 完成配对。**同一个 Bundle ID 可以有使用不同 App Group 的构建。** 归档中的授权可能与当前手机不同，描述文件也可能同时允许多个组。

本机尚未生成配置时可执行以下命令。工具从旧签名读取团队和四个目标的 ID，按 Bundle ID 查询已连接 iPhone 上同一应用的唯一共享组，不读取课表。已有本地配置不会被覆盖。

```bash
python3 Scripts/upgrade_identity.py build/CourseMate.xcarchive --configure --use-connected-iphone
```

构建完成后，将新签名归档或解包后的 App 与旧版签名和手机使用的共享组比较。核对项目包括四个目标的 Bundle ID、签名团队、含前缀的 application-identifier、共享组、运行时组名和手表配对关系。

```bash
python3 Scripts/upgrade_identity.py build/CourseMate.xcarchive --verify build/CourseMate-1.1.0.xcarchive --use-connected-iphone
```

省略 `--use-connected-iphone` 时只会与旧归档比对。请先确认归档与实际安装包一致，尤其是安装渠道会重新签名时。如果校验失败、找不到唯一的组或出现第二个图标，先保留原 App 并检查配置。本地签名配置、构建日志、归档、签名包和课表文件应保留在本机，避免提交或公开分享。

## 在 Xcode 中更新手机

`⌘B` 只在 Mac 上编译。通过 Xcode 覆盖运行时，选择 `CourseMate` 方案，在目标列表中选中原 iPhone，解锁手机后点击 ▶ 或按 `⌘R`。请勿卸载旧版。

## 生成 Xcode 工程

在仓库根目录用 XcodeGen 读取 `project.yml` 并生成 `CourseMate.xcodeproj`。生成的工程已加入 Git 忽略列表。

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodegen generate
```

下方命令仅为当前进程指定 Xcode 路径。如果安装位置不同，请相应调整 `DEVELOPER_DIR`。

## 构建命令

### 构建 iPhone App 及其内嵌组件

```bash
# 使用一个已和 Apple Watch 模拟器配对的 iPhone 模拟器 ID。
# 可通过 `xcrun simctl list pairs` 查看 Phone 后面的 UUID。
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project CourseMate.xcodeproj \
  -scheme CourseMate \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=<PAIRED_IPHONE_SIMULATOR_ID>' \
  -derivedDataPath DerivedData \
  build
```

### 单独构建 watchOS App 和手表小组件

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project CourseMate.xcodeproj \
  -scheme CourseMateWatch \
  -configuration Debug \
  -sdk watchsimulator \
  -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath DerivedData \
  build
```

### 运行回归测试

共享代码的回归测试涵盖存储、备份恢复、触控布局、CSV、排课和手表消息顺序。

```bash
cd SharedCourseKit
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CourseScheduleCheck
```

## 后续方向

- 增加更完整的导入能力，例如 CSV、Excel 或学校教务系统课表解析。
- 加入 CloudKit 或 SwiftData 做跨设备数据同步。
- 完善 Live Activity、锁屏小组件和更多 Watch complication 展示。
- 补充截图、隐私说明、无障碍标签和更多本地化。

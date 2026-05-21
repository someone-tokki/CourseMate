# CourseList_For_IOS

CourseList_For_IOS 是一个面向 iPhone、Apple Watch 和 Widget 的课程表管理 App。项目使用 Swift、SwiftUI、WidgetKit、WatchConnectivity、UserNotifications 和 EventKit 编写，目标是把课程、补课/停课、考试、作业、提醒和手表同步放在一个轻量的本地课表工具里。

## 当前功能

- 周视图课程表：按星期和时间展示课程、额外加课、停课和可显示的事件；支持横向捏合缩放，重叠安排会自动分列显示。
- 课程管理：按学期管理课程、教师、颜色、显示状态和多个授课时间；每个授课时间可单独设置地点。
- 事件管理：支持考试、作业等事件种类；事件可关联课程，可设置时间点或时间段，可标记完成。
- 编辑保护：课程和事件编辑器会保存未完成草稿，避免临时退出后丢失输入。
- 冲突提示：保存课程或事件时会检查同一时间段内可能重叠的安排。
- 个性化设置：支持中英文界面、课表可见时间段、周末显示、日期格式、默认课程时长、默认事件时间模式、考试周显示规则、Widget 与 Watch 显示内容等。
- 本地通知：可为课程和事件生成提醒，并支持提醒范围、自动刷新频率、安静时段、提醒提前时间和当前学期过滤。
- 系统日历同步：可把课程和事件写入 iOS 系统日历，并可移除已同步项目。
- iOS Widget：支持小/中尺寸，可按设置展示下一节课、下一事件或两者中的最近项目，并可设置仅显示当日日程、持续项目切换百分比和时间点事件保留时间。
- Apple Watch App 与 Watch Widget：通过 WatchConnectivity 从 iPhone 同步课程表数据；Watch App 激活时会主动请求最新数据，并刷新 Watch 侧 Widget。
- App 图标资源：包含 iOS App 和 watchOS App 的 AppIcon asset catalog。

## 项目结构

```text
CourseList_For_IOSApp/        iPhone App，包含课表、课程管理、事件管理、设置、通知和系统日历同步
CourseWidget/                 iOS WidgetKit 小组件
WatchCourseList_For_IOSApp/   watchOS App，同步并展示课程表数据
WatchCourseWidget/            watchOS WidgetKit 小组件
SharedCourseKit/              共享数据模型、存储和排课计算逻辑
Config/                       Info.plist 与 entitlements 配置
Assets.xcassets/              App 图标资源，分别位于 iPhone App 与 Watch App target 内
project.yml                   XcodeGen 工程规格
```

## 数据与同步

App 内课程表数据由 `SharedCourseKit` 的模型表示，并通过 App Group `UserDefaults` 在同一设备上的 App 与 Widget 之间共享。

iPhone 与 Apple Watch 之间不能直接共享 App Group 容器，所以跨设备同步使用 WatchConnectivity：

- iPhone App 保存课程表后，会更新 iPhone 侧 App Group，并通过 `WCSession` 推送给 Apple Watch。
- Watch App 启动或激活后会请求最新课程表，写入 Watch 侧 App Group，并刷新 Watch Widget timeline。
- WidgetKit 不会实时常驻刷新，当前实现会在数据变化后触发 timeline reload，并按下一节课/事件时间安排后续刷新。
- 编辑草稿保存在本机 `UserDefaults`，只用于恢复未完成的课程或事件编辑内容。

## 构建注意事项

iPhone target 会嵌入 Watch App target。用命令行构建 iPhone App 时，建议选择一个已经和 Apple Watch 模拟器配对的 iPhone 模拟器，否则 Xcode 可能无法完整处理 Watch companion 关系。

查看可用配对：

```bash
xcrun simctl list pairs
```

然后把 iPhone 设备的 UUID 填到构建命令里的 `<PAIRED_IPHONE_SIMULATOR_ID>`。

## 权限说明

项目当前会用到这些系统能力：

- App Group：让 iOS App、iOS Widget、watchOS App 和 watchOS Widget 在各自设备内共享课表 JSON。
- WatchConnectivity：把 iPhone 的课程表同步到 Apple Watch。
- UserNotifications：生成课程和事件提醒。
- EventKit：把课程和事件同步到系统日历。

示例 App Group 是：

```swift
group.com.example.courselistforios
```

真机调试或上架前，需要在本地把 Bundle ID、App Group 和 Apple Developer Team 改成你自己的值；这些个人开发者信息不建议提交到公开说明里。相关位置包括：

```text
project.yml
Config/*.entitlements
Config/CourseList_For_IOS-Info.plist
Config/WatchCourseList_For_IOSApp-Info.plist
SharedCourseKit/Sources/SharedCourseKit/CourseStorage.swift
```

## 生成 Xcode 工程

本仓库不提交生成出来的 `.xcodeproj`，工程由 XcodeGen 根据 `project.yml` 生成：

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodegen generate
```

生成后会得到：

```text
CourseList_For_IOS.xcodeproj
```

如果系统还没有把 active developer directory 切到 Xcode，可以手动设置：

```bash
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
```

## 构建命令

iPhone App + iOS Widget：

```bash
# 使用一个已和 Apple Watch 模拟器配对的 iPhone 模拟器 ID。
# 可通过 `xcrun simctl list pairs` 查看 Phone 后面的 UUID。
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project CourseList_For_IOS.xcodeproj \
  -scheme CourseList_For_IOS \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=<PAIRED_IPHONE_SIMULATOR_ID>' \
  -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

watchOS App + Watch Widget：

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project CourseList_For_IOS.xcodeproj \
  -scheme CourseList_For_IOSWatch \
  -configuration Debug \
  -sdk watchsimulator \
  -destination 'generic/platform=watchOS Simulator' \
  -derivedDataPath DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

共享排课逻辑校验：

```bash
cd SharedCourseKit
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift run CourseScheduleCheck
```

## 后续方向

- 增加更完整的导入能力，例如 CSV、Excel 或学校教务系统课表解析。
- 加入 CloudKit 或 SwiftData 做跨设备数据同步。
- 完善 Live Activity、锁屏小组件和更多 Watch complication 展示。
- 补充截图、隐私说明、无障碍标签和更多本地化。

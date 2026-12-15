// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SharedCourseKit",
    platforms: [
        .iOS(.v17),
        .watchOS(.v10),
        .macOS(.v14)
    ],
    products: [
        .library(name: "SharedCourseKit", targets: ["SharedCourseKit"]),
        .executable(name: "CourseScheduleCheck", targets: ["CourseScheduleCheck"])
    ],
    targets: [
        .target(name: "SharedCourseKit"),
        .testTarget(name: "SharedCourseKitTests", dependencies: ["SharedCourseKit"]),
        .executableTarget(
            name: "CourseScheduleCheck",
            dependencies: ["SharedCourseKit"]
        )
    ]
)

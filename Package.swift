// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CodexProviderSwitcher",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CodexProviderSwitcherCore", targets: ["CodexProviderSwitcherCore"]),
        .executable(name: "cps", targets: ["cps"]),
    ],
    targets: [
        // Domain / Services / Infrastructure are UI-independent and shared by
        // the menu bar app (built via project.yml / XcodeGen) and the `cps` CLI.
        .target(
            name: "CodexProviderSwitcherCore",
            path: "CodexProviderSwitcher",
            sources: ["Domain", "Services", "Infrastructure"]
        ),
        .executableTarget(
            name: "cps",
            dependencies: ["CodexProviderSwitcherCore"],
            path: "CLI"
        ),
        .testTarget(
            name: "CodexProviderSwitcherCoreTests",
            dependencies: ["CodexProviderSwitcherCore"],
            path: "Tests/CodexProviderSwitcherCoreTests"
        ),
    ]
)

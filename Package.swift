// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MediaJournal",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MediaJournalCore"),
        .executableTarget(name: "MediaJournal", dependencies: ["MediaJournalCore"],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "MediaJournalCoreTests", dependencies: ["MediaJournalCore"]),
    ]
)

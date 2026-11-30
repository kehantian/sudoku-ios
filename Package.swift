// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SudokuCore",
    platforms: [.iOS("26.0"), .macOS(.v13)],
    products: [
        .library(name: "SudokuCore", targets: ["SudokuCore"]),
    ],
    targets: [
        .target(name: "SudokuCore", path: "Sources/SudokuCore"),
        .testTarget(name: "SudokuCoreTests", dependencies: ["SudokuCore"], path: "Tests/SudokuCoreTests"),
    ]
)

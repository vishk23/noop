// swift-tools-version: 5.9
// Prints Android's chart style table from the Swift palette itself (`StrandPalette` under every `ChartStyle`, light
// and dark), so the two platforms cannot drift: `swift run -c release ChartStyleOracle > <Kotlin file>`.
import PackageDescription

let package = Package(
    name: "ChartStyleOracle",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "../../Packages/StrandDesign")],
    targets: [.executableTarget(name: "ChartStyleOracle",
                                dependencies: [.product(name: "StrandDesign", package: "StrandDesign")])]
)

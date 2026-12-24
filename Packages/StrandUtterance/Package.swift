// swift-tools-version: 5.9
import PackageDescription

// The offline reader for spoken log entries ("500 ml Wasser", "zwei Espresso", "3 mal 10 mit 60 Kilo").
// Pure Foundation, no dependencies, so the watch runs it without the phone and the phone runs the very
// same code; `swift test` covers it on any platform.
let package = Package(
    name: "StrandUtterance",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v10)],
    products: [.library(name: "StrandUtterance", targets: ["StrandUtterance"])],
    targets: [
        .target(name: "StrandUtterance"),
        .testTarget(name: "StrandUtteranceTests", dependencies: ["StrandUtterance"]),
    ]
)

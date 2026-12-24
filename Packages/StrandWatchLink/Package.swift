// swift-tools-version: 5.9
import PackageDescription

// The iPhone <-> Apple Watch contract: every value that crosses WatchConnectivity, the queue that carries
// the watch's writes until the phone confirms them, and the training pack. Foundation and StrandTraining
// only (both dependency-free), so the whole contract is tested with `swift test` on any platform and both
// apps compile the very same definitions.
let package = Package(
    name: "StrandWatchLink",
    platforms: [.iOS(.v16), .macOS(.v13), .watchOS(.v10)],
    products: [.library(name: "StrandWatchLink", targets: ["StrandWatchLink"])],
    dependencies: [.package(path: "../StrandTraining")],
    targets: [
        .target(name: "StrandWatchLink", dependencies: ["StrandTraining"]),
        .testTarget(name: "StrandWatchLinkTests", dependencies: ["StrandWatchLink", "StrandTraining"]),
    ]
)

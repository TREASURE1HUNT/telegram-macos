// swift-tools-version:5.9
import Foundation
import PackageDescription

guard let repository = ProcessInfo.processInfo.environment["PROOF_REPOSITORY"],
      let mode = ProcessInfo.processInfo.environment["PROOF_MODE"],
      ["full", "source"].contains(mode) else {
    fatalError("Run .github/native-proof-2399/run.sh {full|source}")
}
let full = mode == "full"

let package = Package(
    name: "NativeProof2399",
    platforms: [.macOS(.v14)],
    dependencies: [.package(path: "\(repository)/packages/PlatformServices")] + (
        full ? [.package(path: "\(repository)/packages/PlatformMac")] : []
    ),
    targets: [
        .testTarget(
            name: "NativeProofTests",
            dependencies: [.product(name: "PlatformServices", package: "PlatformServices")] + (
                full ? [.product(name: "PlatformMac", package: "PlatformMac")] : []
            ),
            swiftSettings: full ? [.define("PROOF_FULL_PLATFORM")] : []
        )
    ]
)

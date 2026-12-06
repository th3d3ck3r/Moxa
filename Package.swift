// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Moxa",
    platforms: [.macOS("15.0")],
    targets: [
        // Reads and writes the Mac's System Management Controller (fans).
        .target(name: "MoxaSMC", path: "Sources/MoxaSMC"),
        .executableTarget(name: "Moxa", dependencies: ["MoxaSMC"], path: "Sources/Moxa"),
        // Tiny helper that changes fan speeds; runs with admin rights only when asked.
        .executableTarget(name: "moxa-fan", dependencies: ["MoxaSMC"], path: "Sources/moxa-fan"),
    ]
)

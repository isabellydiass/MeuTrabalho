// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "MeuTrabalho",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MeuTrabalho", targets: ["MeuTrabalho"])],
    targets: [
        .target(name: "MeuTrabalhoCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "MeuTrabalhoImages", dependencies: ["MeuTrabalhoCore"]),
        .executableTarget(name: "MeuTrabalho", dependencies: ["MeuTrabalhoCore", "MeuTrabalhoImages"]),
        .testTarget(name: "MeuTrabalhoCoreTests", dependencies: ["MeuTrabalhoCore"]),
        .testTarget(name: "MeuTrabalhoImagesTests", dependencies: ["MeuTrabalhoImages", "MeuTrabalhoCore"]),
        .testTarget(name: "MeuTrabalhoAppTests", dependencies: ["MeuTrabalho", "MeuTrabalhoCore"])
    ],
    swiftLanguageModes: [.v5]
)

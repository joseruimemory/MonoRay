// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MonoRay",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "MonoRayCore", targets: ["MonoRayCore"]),
        .executable(name: "MonoRayApp", targets: ["MonoRayApp"]),
    ],
    targets: [
        .target(name: "MonoRayCore"),
        .executableTarget(name: "MonoRayApp", dependencies: ["MonoRayCore"]),
        .testTarget(name: "MonoRayCoreTests", dependencies: ["MonoRayCore"]),
    ]
)

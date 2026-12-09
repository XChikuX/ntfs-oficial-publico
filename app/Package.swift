// swift-tools-version:5.9
// NTFS Oficial app package: the Motor (no UI, testable) and the SwiftUI app.
// No external dependencies and no resources (the strings live in code: Shared/Texto.swift).
import PackageDescription

let package = Package(
    name: "NTFSOficial",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NTFSOficial", targets: ["NTFSOficial"]),
        .library(name: "NTFSOficialMotor", targets: ["NTFSOficialMotor"]),
    ],
    targets: [
        .target(
            name: "NTFSOficialMotor",
            linkerSettings: [.linkedFramework("DiskArbitration")]
        ),
        .executableTarget(
            name: "NTFSOficial",
            dependencies: ["NTFSOficialMotor"]
        ),
        .testTarget(
            name: "NTFSOficialMotorTests",
            dependencies: ["NTFSOficialMotor"]
        ),
    ]
)

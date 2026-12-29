// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Bolo",
    platforms: [.macOS("13.3")],
    products: [.executable(name: "Bolo", targets: ["Bolo"])],
    targets: [
        .binaryTarget(
            name: "whisper",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-b5907-xcframework.zip",
            checksum: "2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c"
        ),
        .target(name: "BoloCore", dependencies: ["whisper"]),
        .target(name: "ObjCTry"),
        .executableTarget(
            name: "Bolo",
            dependencies: ["BoloCore", "ObjCTry"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "BoloCoreTests", dependencies: ["BoloCore"]),
    ]
)

// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SamsungMirror",
    platforms: [.macOS(.v13)],
    products: [
        // Declarar la librería hace que Xcode le cree su esquema (necesario para las previews).
        .library(name: "MirrorKit", targets: ["MirrorKit"]),
        .executable(name: "SamsungMirror", targets: ["SamsungMirror"]),
    ],
    targets: [
        // Todo el código (núcleo, consola e interfaz). Las previews de SwiftUI se ven aquí.
        .target(name: "MirrorKit", path: "Sources/MirrorKit"),
        // Ejecutable mínimo que arranca MirrorKit.
        .executableTarget(name: "SamsungMirror", dependencies: ["MirrorKit"], path: "Sources/SamsungMirror"),
    ]
)

// swift-tools-version:5.10
// Modified by dteh on 2026-12-20 for ITPP129 Print, based on Munbyn Easy Print by Austin Blade (GPL-2.0-or-later).
import PackageDescription

let package = Package(
    name: "MunbynEasyPrint",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MunbynEasyPrint", targets: ["MunbynEasyPrint"]),
    ],
    targets: [
        // Pure encoding / decoding: LZO, TSPL, rasterizing, IPP wire format.
        .target(name: "PrintCore"),
        // The menu bar app: IPP server, CUPS queue, CoreBluetooth transport, UI.
        .executableTarget(name: "MunbynEasyPrint", dependencies: ["PrintCore"]),
        .testTarget(name: "PrintCoreTests", dependencies: ["PrintCore"]),
    ]
)

// swift-tools-version: 5.10
// VofficeKit: everything in the Mac app that is not a screen. VofficeCore is the generated UniFFI binding of
// voffice-core (all format and document logic, in Rust); VofficeKit adds the Mac glue: file kinds, opening and
// saving, and turning core records into AppKit text, pictures and drawings.
// Run scripts/build-core.sh first: it makes Generated/ and Sources/VofficeCore/DocumentsFFI.swift.
import PackageDescription

let package = Package(
    name: "VofficeKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "VofficeKit", targets: ["VofficeKit"]),
    ],
    targets: [
        .binaryTarget(name: "documents_ffiFFI", path: "Generated/documents_ffiFFI.xcframework"),
        .target(name: "VofficeCore", dependencies: ["documents_ffiFFI"], path: "Sources/VofficeCore"),
        .target(name: "VofficeKit", dependencies: ["VofficeCore"], path: "Sources/VofficeKit"),
        .testTarget(name: "VofficeKitTests", dependencies: ["VofficeKit"], path: "Tests/VofficeKitTests"),
    ]
)

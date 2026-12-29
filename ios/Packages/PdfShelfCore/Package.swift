// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PdfShelfCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PdfShelfCore", targets: ["PdfShelfCore"])],
    targets: [
        .target(name: "PdfShelfCore"),
        .testTarget(name: "PdfShelfCoreTests", dependencies: ["PdfShelfCore"])
    ]
)

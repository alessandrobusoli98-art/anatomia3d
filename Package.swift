// swift-tools-version:6.0
import PackageDescription

let common: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "Anatomy3DPro",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .executable(name: "Anatomy3DPro", targets: ["Anatomy3DProApp"]),
        .executable(name: "a3dtool", targets: ["a3dtool"]),
        .library(name: "AnatomyCore", targets: ["AnatomyCore"]),
        .library(name: "AnatomyUI", targets: ["AnatomyUI"]),
    ],
    targets: [
        // 1. Database anatomico + formato dati (nessuna dipendenza grafica)
        .target(
            name: "AnatomyCore",
            resources: [.copy("Resources/districts.json"), .copy("Resources/fulldetail.json"),
                        .copy("Resources/junctions.json")],
            swiftSettings: common,
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // 2. Pipeline di importazione (OBJ / glTF-GLB / USD-USDZ-STL-PLY)
        .target(
            name: "AnatomyImport",
            dependencies: ["AnatomyCore"],
            resources: [.copy("Resources/curated_it_la.tsv"), .copy("Resources/curated_en.tsv")],
            swiftSettings: common
        ),
        // 3. Motore di rendering Metal
        .target(
            name: "AnatomyRender",
            dependencies: ["AnatomyCore"],
            resources: [.copy("Resources/Shaders.metal")],
            swiftSettings: common
        ),
        // 4. Interfaccia utente
        .target(
            name: "AnatomyUI",
            dependencies: ["AnatomyCore", "AnatomyRender", "AnatomyImport"],
            resources: [.copy("Resources/AppIcon.png"), .copy("Resources/LogoMark.png"),
                        .copy("Resources/GlassReveal.metal")],
            swiftSettings: common
        ),
        .executableTarget(name: "Anatomy3DProApp", dependencies: ["AnatomyUI"], swiftSettings: common),
        .executableTarget(name: "a3dtool", dependencies: ["AnatomyImport", "AnatomyCore", "AnatomyRender"], swiftSettings: common),
        .testTarget(
            name: "AnatomyTests",
            dependencies: ["AnatomyCore", "AnatomyImport", "AnatomyRender"],
            swiftSettings: common
        ),
    ]
)

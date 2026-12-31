// swift-tools-version: 6.1

import PackageDescription

// AetherEngine 7.87.0, with the parts Thor doesn't use left out. See CHANGES.md.
let package = Package(
    name: "AetherEngine",
    platforms: [.tvOS("17.4"), .iOS("17.4")],
    products: [.library(name: "AetherEngine", targets: ["AetherEngine"])],
    // The second layer of Profile 7 FEL movies, and the height speakers of TrueHD Atmos and DTS:X.
    // All off unless Thor asks for them, with LoadOptions.
    traits: [
        .default(enabledTraits: ["DualLayerDolbyVision", "TrueHDObjectAudio", "DTSXObjectAudio"]),
        "DualLayerDolbyVision", "TrueHDObjectAudio", "DTSXObjectAudio",
    ],
    dependencies: [
        // The same files as FFmpegBuild, without its whole history: about 890 MB less for every build to fetch.
        // An exact version, because tools/sources.sh offers the source of just that one.
        .package(url: "https://github.com/superuser404notfound/FFmpegBuild-SPM", exact: "4.4.0"),
        .package(url: "https://github.com/superuser404notfound/LibDovi", .upToNextMinor(from: "2.3.0")),
        // The TrueHD Atmos decoder. Its licenses are in Licenses/.
        .package(url: "https://github.com/superuser404notfound/LibTrueHD", .upToNextMinor(from: "3.3.0")),
    ],
    targets: [
        .target(
            name: "AetherEngine",
            dependencies: [
                .product(name: "AetherFFmpegBuild", package: "FFmpegBuild-SPM"),
                .product(name: "Dovi", package: "LibDovi"),
                .product(name: "TrueHD", package: "LibTrueHD", condition: .when(traits: ["TrueHDObjectAudio"])),
            ],
            resources: [
                .copy("Resources/silent-atmos.mp4"),
                .copy("Resources/PrivacyInfo.xcprivacy"),
            ],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVKit"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("AudioToolbox"),
            ]
        ),
    ]
)

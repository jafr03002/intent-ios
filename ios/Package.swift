// swift-tools-version: 6.2

import PackageDescription

// Built two ways from the same sources:
// - xtool (WSL) for installs on a real iPhone: reads this file + xtool.yml.
// - Xcode on the GitHub macOS runner for the simulator: reads project.yml (XcodeGen).
// Keep the IntentKit product list here in sync with project.yml.
let package = Package(
    name: "Intent",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // An xtool project contains exactly one library product: the app.
        .library(name: "Intent", targets: ["Intent"]),
    ],
    dependencies: [
        .package(path: "Packages/IntentKit"),
        .package(url: "https://github.com/RevenueCat/purchases-ios-spm", from: "5.0.0"),
        .package(url: "https://github.com/getsentry/sentry-cocoa", exact: "9.35.0"),
        .package(url: "https://github.com/PostHog/posthog-ios", exact: "4.5.10", traits: []),
    ],
    targets: [
        .target(
            name: "Intent",
            dependencies: [
                .product(name: "IntentCore", package: "IntentKit"),
                .product(name: "IntentDesign", package: "IntentKit"),
                .product(name: "IntentMotion", package: "IntentKit"),
                .product(name: "IntentAPI", package: "IntentKit"),
                .product(name: "IntentAuth", package: "IntentKit"),
                .product(name: "RevenueCat", package: "purchases-ios-spm"),
                .product(name: "Sentry", package: "sentry-cocoa"),
                .product(name: "PostHog", package: "posthog-ios"),
            ],
            // For App Store uploads only, which are built from project.yml.
            exclude: ["PrivacyInfo.xcprivacy"]
        ),
    ]
)

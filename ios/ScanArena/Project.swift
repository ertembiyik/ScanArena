import ProjectDescription
import ProjectDescriptionHelpers

let project = Project(
    name: "ScanArena",
    // No automatic schemes: one named ScanArena would make the workspace's `xcodebuild -scheme ScanArena` ambiguous.
    options: projectOptions(),
    settings: .settings(
        base: projectSettings,
        configurations: [
            debugConfiguration(xcconfig: "../xcconfigs/Debug.xcconfig"),
            releaseConfiguration(xcconfig: "../xcconfigs/Release.xcconfig"),
        ],
    ),
    targets: [
        .target(
            name: "ScanArena",
            destinations: [.iPhone],
            product: .app,
            bundleId: "$(BUNDLE_ID)",
            deploymentTargets: deploymentTargets,
            infoPlist: .extendingDefault(with: [
                "CFBundleDisplayName": "$(BUNDLE_DISPLAY_NAME)",
                "CFBundleShortVersionString": "$(MARKETING_VERSION)",
                "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
                "ITSAppUsesNonExemptEncryption": false,
                "NSCameraUsageDescription": "ScanArena uses the camera and LiDAR to scan your space into a playable map.",
                "UILaunchScreen": [:],
                "UIRequiredDeviceCapabilities": ["arkit"],
                "UISupportedInterfaceOrientations": ["UIInterfaceOrientationLandscapeRight"],
                // Scans are pulled off the device from the app's Documents folder.
                "UIFileSharingEnabled": true,
                "LSSupportsOpeningDocumentsInPlace": true,
                "UIApplicationSceneManifest": [
                    "UIApplicationSupportsMultipleScenes": false,
                    "UISceneConfigurations": [
                        "UIWindowSceneSessionRoleApplication": [
                            [
                                "UISceneConfigurationName": "Default Configuration",
                                "UISceneDelegateClassName": "$(PRODUCT_MODULE_NAME).SceneDelegate",
                            ]
                        ]
                    ],
                ],
            ]),
            buildableFolders: ["Sources"],
            dependencies: [
                .project(target: "ArenaPlayKit", path: "../Features/ArenaPlayKit"),
                .project(target: "ScanCaptureKit", path: "../Features/ScanCaptureKit"),
            ],
            settings: .settings(base: swift6Settings.merging(mainActorIsolation), defaultSettings: .recommended),
        )
    ],
    resourceSynthesizers: resourceSynthesizers,
)

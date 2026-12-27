import ProjectDescription
import ProjectDescriptionHelpers

let project = moduleProject(
    name: "ScanCaptureKit",
    dependencies: [
        .project(target: "ScanRecordingKit", path: "../../Core/Services/ScanRecordingKit")
    ],
    mainActorByDefault: true,
    hasTests: true,
)

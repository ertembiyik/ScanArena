import ProjectDescription

public let appLanguages = ["en"]

public func projectOptions() -> Project.Options {
    .options(automaticSchemesOptions: .disabled, defaultKnownRegions: appLanguages + ["Base"], developmentRegion: "en")
}

public let resourceSynthesizers = [ResourceSynthesizer].default

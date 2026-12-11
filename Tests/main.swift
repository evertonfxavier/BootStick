import Foundation

// Deterministic language: must be set before anything reads `Lang.current` (it is resolved once).
setenv("BOOTSTICK_LANG", "en", 1)

registerLayoutAndMBRTests()
registerPackageTests()
registerDiskAndCLITests()
registerLocalizationTests()
registerFATTests()
registerGPTTests()
registerISOCopierTests()
registerVentoyConfigTests()
registerFeatureTests()
registerBootThemeTests()
registerImageE2ETests()

// usage: test-runner [name-filter]   (e.g. "e2e" runs only the disk-image tests)
exit(runAllTests(filter: CommandLine.arguments.dropFirst().first))

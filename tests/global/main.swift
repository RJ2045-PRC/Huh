import AppKit

func runChecks() throws {
    let app = NSApplication.shared
    Language.setInterface(.chinese)
    Language.setOutput(.followUI)
    checkLanguages()
    app.setActivationPolicy(.accessory)
    let size = CGSize(width: 1200, height: 800)
    let image = sampleScreen(size)
    checkWindowCapture()
    checkWheelSize()
    checkSignalAudioQueue()
    checkSizeControls()
    checkPrompts()
    try checkSourceSharing()
    try checkContextWindows()
    try checkMarkIcons()
    let records = try checkPracticeArchive(size: size, image: image, directory: URL(fileURLWithPath: CommandLine.arguments[1]))
    let archive = records.archive
    let mark = records.mark
    let folder = records.folder
    try checkCreator(archive.directory)
    try checkIntentExchange(archive.directory)
    try checkPluginShare(HistoryGroup(id:folder,marks:[mark]),root:archive.directory)
    try checkWindowExport(archive.directory)
    try checkWindowSnapshots(archive.directory)
    checkControlBoxes()
    checkFieldSelection()
    checkFreezeInteractions()
    try checkRecordPictures()
    let hotKeys = checkShortcutRegistration()
    defer { withExtendedLifetime(hotKeys) {} }
    let draft = try records.checkDraftAndAnchors()
    records.compareWheels(nil)
    try records.checkWheelContext(nil)
    let manifestURL=URL(fileURLWithPath:"mac/Resources/HuhLeague.json")
    let league = try records.checkLeaguePack(draft, manifestURL: manifestURL)
    try checkPresets(mark,folder:folder)
    try checkPresetExchange(archive.directory)
    try records.checkContextFormatting(draft)
    try records.checkHistoryCopy()
    try records.checkStudyPack(draft, manifestURL: manifestURL, league: league)
    try checkGlyphMotion(size: size, image: image)
}

try runChecks()

import Testing
@testable import OrchestratorCore

@Test func semverParsesPlainAndVPrefixed() {
    #expect(Semver("1.2.3")?.major == 1)
    #expect(Semver("1.2.3")?.minor == 2)
    #expect(Semver("1.2.3")?.patch == 3)
    #expect(Semver("v1.2.3")?.description == "1.2.3")
    #expect(Semver("V10.20.30")?.major == 10)
    #expect(Semver(" 1.2.3\n")?.description == "1.2.3")
    #expect(Semver("1.2.3") == Semver("v1.2.3"))
    #expect(Semver("0.0.0")?.description == "0.0.0")
}

@Test func semverRejectsInvalidAndPreRelease() {
    #expect(Semver("") == nil)
    #expect(Semver("1.2") == nil)
    #expect(Semver("1.2.3.4") == nil)
    #expect(Semver("1.x.3") == nil)
    #expect(Semver("abc") == nil)
    #expect(Semver("1.2.3-beta") == nil)
    #expect(Semver("1.2.3-beta.1") == nil)
    #expect(Semver("v1.2.3-rc1") == nil)
    #expect(Semver("1.2.3+build5") == nil)
}

@Test func semverOrdersNumericallyComponentByComponent() {
    #expect(Semver("1.9.9")! < Semver("1.10.0")!)
    #expect(Semver("1.0.1")! < Semver("1.0.2")!)
    #expect(Semver("1.0.1")! < Semver("1.2.0")!)
    #expect(Semver("1.0.1")! < Semver("2.0.0")!)
    #expect(!(Semver("1.2.0")! < Semver("1.0.1")!))
    #expect(Semver("1.2.3")! == Semver(major: 1, minor: 2, patch: 3))
    #expect(Semver("1.2.3")! <= Semver("1.2.3")!)
}

@Test func isNewerTriggersOnAnyNumericIncrease() {
    let current = Semver("1.0.1")!
    #expect(UpdateVerifier.isNewer(current: current, remote: Semver("1.0.2")!))
    #expect(UpdateVerifier.isNewer(current: current, remote: Semver("1.2.0")!))
    #expect(UpdateVerifier.isNewer(current: current, remote: Semver("2.0.0")!))
    #expect(!UpdateVerifier.isNewer(current: Semver("1.2.0")!, remote: Semver("1.0.1")!))
    #expect(!UpdateVerifier.isNewer(current: current, remote: current))
    #expect(!UpdateVerifier.isNewer(current: Semver("2.0.0")!, remote: Semver("1.99.99")!))
}

@Test func parseMountPointPicksFirstNonEmptyString() {
    let plist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
      <key>system-entities</key>
      <array>
        <dict>
          <key>dev-entry</key>
          <string>/dev/disk4</string>
          <key>mount-point</key>
          <string></string>
        </dict>
        <dict>
          <key>mount-point</key>
          <string/>
        </dict>
        <dict>
          <key>dev-entry</key>
          <string>/dev/disk5</string>
          <key>mount-point</key>
          <string>/Volumes/Resource Orchestrator</string>
        </dict>
      </array>
    </dict>
    </plist>
    """
    #expect(UpdateVerifier.parseMountPoint(plist: plist) == "/Volumes/Resource Orchestrator")
    #expect(UpdateVerifier.parseAttachedDevice(plist: plist) == "/dev/disk4")
}

@Test func parseMountPointDecodesEntitiesAndAllowsNoMountPoint() {
    #expect(UpdateVerifier.parseMountPoint(
        plist: "<key>mount-point</key><string>/Volumes/A &amp; B</string>"
    ) == "/Volumes/A & B")
    #expect(UpdateVerifier.parseMountPoint(
        plist: "<key>mount-point</key><string>  \n</string><key>dev-entry</key><string>/dev/disk7</string>"
    ) == nil)
    #expect(UpdateVerifier.parseAttachedDevice(
        plist: "<key>dev-entry</key><string>/dev/rdisk4s1</string>"
    ) == nil)
}

@Test func bundleRootFromExecutablePathAcceptsOnlyContentsMacOSDirectly() {
    #expect(UpdateVerifier.bundleRootFromExecutablePath("/Applications/X.app/Contents/MacOS/X") == "/Applications/X.app")
    #expect(UpdateVerifier.bundleRootFromExecutablePath(
        "/Applications/Resource Orchestrator.app/Contents/MacOS/ResourceOrchestrator"
    ) == "/Applications/Resource Orchestrator.app")
    #expect(UpdateVerifier.bundleRootFromExecutablePath("/Applications/X.app/Contents/MacOS/sub/X") == nil)
    #expect(UpdateVerifier.bundleRootFromExecutablePath("/Applications/X.app/Contents/MacOS/") == nil)
    #expect(UpdateVerifier.bundleRootFromExecutablePath("/Applications/X.app/Contents/Resources/X") == nil)
    #expect(UpdateVerifier.bundleRootFromExecutablePath("/Applications/X/Contents/MacOS/X") == nil)
    #expect(UpdateVerifier.bundleRootFromExecutablePath("Applications/X.app/Contents/MacOS/X") == nil)
    #expect(UpdateVerifier.bundleRootFromExecutablePath("") == nil)
}

@Test func translocatedBundleIsStillAnAppRootButCallerRefusesIt() {
    let root = UpdateVerifier.bundleRootFromExecutablePath(
        "/private/var/folders/x/AppTranslocation/abc/d/X.app/Contents/MacOS/X"
    )
    #expect(root?.contains("AppTranslocation") == true)
}

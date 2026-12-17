cask "osprey" do
  version "1.2.1"
  sha256 "80e4da4c3b611ccfced95fa215b873bebb999e78f34b40c176cb988dc9fd484a"

  url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/Osprey-macOS-arm64.zip"
  name "Osprey"
  desc "Native hardware telemetry, system monitor & desktop HUD for macOS"
  homepage "https://github.com/kraloveckey/osprey"

  depends_on arch: :arm64
  depends_on macos: ">= :sonoma"

  app "Osprey.app"
  binary "#{appdir}/Osprey.app/Contents/MacOS/osprey-cli", target: "osprey"

  zap trash: [
    "~/Library/Preferences/com.kraloveckey.osprey.plist",
    "~/Library/Application Support/Osprey",
  ]
end

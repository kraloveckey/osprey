cask "osprey" do
  version "1.2.2"
  sha256 "de7cae5fe88b98cbfaabbbffa2622945e860ea75d195455b6083084b81f1c3bf"

  url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/Osprey-macOS-universal.zip"
  name "Osprey"
  desc "Native hardware telemetry, system monitor & desktop HUD for macOS"
  homepage "https://github.com/kraloveckey/osprey"

  depends_on macos: ">= :sonoma"

  app "Osprey.app"
  binary "#{appdir}/Osprey.app/Contents/MacOS/osprey-cli", target: "osprey"

  zap trash: [
    "~/Library/Preferences/com.kraloveckey.osprey.plist",
    "~/Library/Application Support/Osprey",
  ]
end

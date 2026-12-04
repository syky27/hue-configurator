cask "hue-configurator" do
  # version and sha256 are rewritten by .github/workflows/update-cask.yml on each release
  version "1.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/syky27/hue-configurator/releases/download/v#{version}/hue-configurator-v#{version}.dmg"
  name "Hue Configurator"
  desc "Set up a Philips Hue home from your computer (not a Signify product)"
  homepage "https://github.com/syky27/hue-configurator"

  livecheck do
    url :url
    strategy :github_latest
  end

  auto_updates false
  depends_on :macos

  app "Hue Configurator.app"

  zap trash: [
    "~/Library/Application Support/io.github.syky27.hueSetup",
    "~/Library/Caches/io.github.syky27.hueSetup",
    "~/Library/HTTPStorages/io.github.syky27.hueSetup",
    "~/Library/Preferences/io.github.syky27.hueSetup.plist",
    "~/Library/Saved Application State/io.github.syky27.hueSetup.savedState",
  ]
end

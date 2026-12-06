cask "hue-configurator" do
  # version and sha256 are rewritten by .github/workflows/update-cask.yml on each release
  version "1.1.0"
  sha256 "8f1f587f78b3a6cfb9f5c50e9d279bc737fd2b1211bd0602bc72c3abc17a0834"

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
    "~/Library/Application Support/cz.syky.hueconfigurator",
    "~/Library/Caches/cz.syky.hueconfigurator",
    "~/Library/HTTPStorages/cz.syky.hueconfigurator",
    "~/Library/Preferences/cz.syky.hueconfigurator.plist",
    "~/Library/Saved Application State/cz.syky.hueconfigurator.savedState",
  ]
end

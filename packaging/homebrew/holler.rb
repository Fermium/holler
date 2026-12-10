cask "holler" do
  version "0.0.0"
  sha256 "REPLACED_BY_THE_FIRST_RELEASE"

  url "https://fermium.ltd.uk/apps/holler/releases/#{version}/Holler-#{version}.dmg"
  name "Holler"
  desc "Big, loud notifications for AI agents: chime, voice and big type on screen"
  homepage "https://fermium.ltd.uk/apps/holler/"

  livecheck do
    url "https://fermium.ltd.uk/apps/holler/latest.json"
    strategy :json do |json|
      json["version"]
    end
  end

  auto_updates true
  depends_on macos: :tahoe
  depends_on arch: :arm64

  app "Holler.app"

  uninstall quit:       "com.fermium.holler",
            login_item: "Holler"

  zap trash: [
    "~/Library/Application Support/Holler",
    "~/Library/Caches/Holler",
    "~/Library/Caches/com.fermium.holler",
    "~/Library/Logs/Holler",
    "~/Library/Preferences/com.fermium.holler.plist",
  ]
end

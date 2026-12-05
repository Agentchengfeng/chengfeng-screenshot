cask "rockshot" do
  version "2.2.0"
  sha256 "79a4f85b14b24a19a1d96dd6619efb1ac0c73329c86d119a3ce0277648218a3d"

  url "https://github.com/joeseesun/rockshot/releases/download/v#{version}/Rockshot-v#{version}.dmg"
  name "Rockshot"
  desc "Native screenshots, recording, annotation, and editing from the menu bar"
  homepage "https://qiaomu.ai/"

  auto_updates true
  depends_on macos: :ventura

  app "Rockshot.app"
  binary "#{appdir}/Rockshot.app/Contents/Helpers/rockshot"

  # Rockshot's Install button and install.sh link /usr/local/bin/rockshot, which is
  # Homebrew's bin on Intel Macs, so the `binary` link would find it taken.
  # Drop a link there that points into an app's Helpers/rockshot; leave anything else.
  preflight_steps do
    remove "bin/rockshot", base: :homebrew_prefix, symlink_target_contains: ".app/Contents/Helpers/rockshot"
  end

  zap trash: [
    "~/.config/rockshot",
    "~/Library/Application Support/Rockshot",
    "~/Library/HTTPStorages/ai.qiaomu.rockshot",
    "~/Library/Logs/Rockshot",
    "~/Library/Preferences/ai.qiaomu.rockshot.plist",
  ]
end

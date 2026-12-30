# Homebrew cask for PWE Monitor (the token stays `pwe-mac-monitor` — it is an address).
#
# This file is ready to publish as a personal tap. To set one up:
#
#   gh repo create kenshinice-ai/homebrew-tap --public --clone
#   mkdir -p homebrew-tap/Casks && cp Casks/pwe-mac-monitor.rb homebrew-tap/Casks/
#   cd homebrew-tap && git add -A && git commit -m "Add pwe-mac-monitor" && git push
#
# People then install with:
#
#   brew install --cask kenshinice-ai/tap/pwe-mac-monitor
#
# Remember to update version and sha256 on every release.

cask "pwe-mac-monitor" do
  version "1.11.0"
  sha256 "69422541327fae5ecc0fb9c434ee1053e969dedba57f18faadbbf7f5e0ed5f7a"

  url "https://github.com/kenshinice-ai/pwemacmonitor/releases/download/v#{version}/PWE-MAC-MONITOR-#{version}.dmg"
  name "PWE Monitor"
  desc "Menu-bar hardware monitor for Apple Silicon Macs"
  homepage "https://github.com/kenshinice-ai/pwemacmonitor"

  # From 1.9 the app updates itself with Sparkle once its "Update Automatically" is on. With this,
  # `brew upgrade` compares the app's own version and replaces only a copy older than this cask
  # (Homebrew 6.0.0).
  auto_updates true
  depends_on arch: :arm64
  depends_on macos: :sonoma

  # Renamed in 1.4.0. An upgrade from an older cask removes the old bundle, because Homebrew
  # uninstalls using the definition saved at install time — which still names the old app.
  app "PWE Monitor.app"

  # This one lives in the menu bar and is therefore almost always running when an upgrade
  # arrives. Without this, brew replaces the bundle underneath the running process: the old
  # code keeps running, the menu bar keeps showing the old version, and the upgrade looks
  # like it silently did nothing.
  uninstall quit: "au.com.pwe.macmonitor"

  zap trash: [
    "~/Library/Caches/au.com.pwe.macmonitor",
    "~/Library/HTTPStorages/au.com.pwe.macmonitor",
    "~/Library/Preferences/au.com.pwe.macmonitor.plist",
  ]
end

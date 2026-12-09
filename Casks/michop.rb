cask "michop" do
  version "0.5.0"
  # scripts/release.sh rewrites version and sha256; all zeros fails closed until the first release.
  sha256 "f3d1d075694747605f7e8430ba6d548ee9ee3a5ea1c10de6d3d8152077fc90b6"

  url "https://github.com/lp250isme/michop/releases/download/v#{version}/MicHop-v#{version}-macos-arm64.zip"
  name "MicHop"
  desc "Share one USB microphone between two Macs over LAN or Tailscale"
  homepage "https://github.com/lp250isme/michop"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sonoma
  depends_on cask: "blackhole-2ch"

  app "MicHop.app"

  # Self-signed, not notarized: drop the download quarantine so Gatekeeper does not block first launch.
  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-dr", "com.apple.quarantine", "{{appdir}}/MicHop.app"],
        writable_paths: ["MicHop.app"],
        writable_base:  :appdir
  end

  uninstall quit: "me.kv.michop"

  zap trash: [
    "~/.config/michop",
    "~/Library/Preferences/me.kv.michop.plist",
  ]
end

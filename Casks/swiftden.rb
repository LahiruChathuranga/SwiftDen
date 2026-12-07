cask "swiftden" do
  version "1.7.0"
  sha256 "3b280cfb5bd709ab488e394f2cac60611092e1e0914987b75d30f3ff38297352"

  url "https://github.com/LahiruChathuranga/SwiftDen/releases/download/v#{version}/SwiftDen-#{version}.dmg"
  name "SwiftDen"
  desc "Native macOS Swift & SwiftUI Playground IDE in Liquid Glass design"
  homepage "https://github.com/LahiruChathuranga/SwiftDen"

  depends_on macos: :tahoe

  app "SwiftDen.app"

  zap trash: [
    "~/Library/Application Support/SwiftDen",
    "~/Library/Caches/SwiftDen",
    "~/Library/Preferences/com.lahiruchathuranga.SwiftDen.plist",
  ]
end

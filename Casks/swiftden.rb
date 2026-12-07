cask "swiftden" do
  version "1.7.1"
  sha256 "12883ab3828db1449a2987799380f8f999df2475e646548012dfb4c9129685a7"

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

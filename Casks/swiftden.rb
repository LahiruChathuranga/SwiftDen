cask "swiftden" do
  version "1.6.4"
  sha256 "68794ac2ef78eec74ceb77250376c280bf03ad7bb7686f96ac745cb967feb945"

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

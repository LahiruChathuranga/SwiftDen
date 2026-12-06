cask "swiftpane" do
  version "1.2.0"
  sha256 "fde585f44aa35e37cc411dde21d4274694d0f013366ccb2747ab8aeba0f4cc4c"

  url "https://github.com/LahiruChathuranga/SwiftPane/releases/download/v#{version}/SwiftPane-#{version}.dmg"
  name "SwiftPane"
  desc "Native macOS Swift & SwiftUI Playground IDE in Liquid Glass design"
  homepage "https://github.com/LahiruChathuranga/SwiftPane"

  depends_on macos: ">= :tahoe"

  app "SwiftPane.app"

  zap trash: [
    "~/Library/Application Support/SwiftPane",
    "~/Library/Caches/SwiftPane",
    "~/Library/Preferences/com.lahiruchathuranga.SwiftPane.plist",
  ]
end

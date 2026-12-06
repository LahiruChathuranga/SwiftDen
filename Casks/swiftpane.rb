cask "swiftpane" do
  version "1.2.1"
  sha256 "9e3c396c31c04004890f864484363e01910337195f37da75c39e90df0c828a28"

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

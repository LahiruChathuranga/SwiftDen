cask "swiftpane" do
  version "1.6.0"
  sha256 "0eed113fcd7a3cd8563d262d26538dd36ed41b046a7c1adf73daf77daa0c19f3"

  url "https://github.com/LahiruChathuranga/SwiftPane/releases/download/v#{version}/SwiftPane-#{version}.dmg"
  name "SwiftPane"
  desc "Native macOS Swift & SwiftUI Playground IDE in Liquid Glass design"
  homepage "https://github.com/LahiruChathuranga/SwiftPane"

  depends_on macos: :tahoe

  app "SwiftPane.app"

  zap trash: [
    "~/Library/Application Support/SwiftPane",
    "~/Library/Caches/SwiftPane",
    "~/Library/Preferences/com.lahiruchathuranga.SwiftPane.plist",
  ]
end

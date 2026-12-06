cask "swiftpane" do
  version "1.4.0"
  sha256 "189813e8fad25053f28959e03f5d49ad6b9cc051c7a1002873e81f1184423462"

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

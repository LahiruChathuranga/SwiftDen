cask "swiftpane" do
  version "1.5.0"
  sha256 "7ea9fe0eb3941efae57a4292ce65d33ccad457de5e69beab4d3ab5d3acd331fd"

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

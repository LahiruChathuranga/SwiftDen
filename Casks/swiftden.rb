cask "swiftden" do
  version "1.7.2"
  sha256 "10abeffe774b7009a8828d27ff703d243606e85a3b98abf48ebe7e47e4a85f2c"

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

# SPDX-License-Identifier: MIT

cask "tabtop" do
  version :latest
  sha256 :no_check

  url "https://github.com/coreyhulen/tabtop/releases/latest/download/Tabtop.zip"
  name "Tabtop"
  desc "Tile manager whose workspaces look and act like browser tabs"
  homepage "https://github.com/coreyhulen/tabtop"

  auto_updates true
  depends_on macos: :sonoma

  app "Tabtop.app"
  binary "#{appdir}/Tabtop.app/Contents/Helpers/tabtop"

  uninstall quit: "com.coreyhulen.tabtop"

  zap trash: [
    "~/Library/Application Support/Tabtop",
    "~/Library/Preferences/com.coreyhulen.tabtop.plist",
  ]
end

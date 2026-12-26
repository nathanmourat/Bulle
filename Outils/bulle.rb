# Formule Homebrew. Le dépôt étant privé, elle marche seulement avec un DMG déjà sur le Mac :
#   Outils/dmg.sh && brew install --cask ./Outils/bulle.rb
cask "bulle" do
  version "4.0"
  sha256 :no_check
  url "file://#{File.expand_path("../build", __dir__)}/Bulle-#{version}.dmg"
  name "Bulle"
  desc "Dock en verre pour Mac"
  homepage "https://github.com/nathanmourat/Bulle"
  depends_on macos: ">= :tahoe"
  app "Bulle.app"
end

# Formule Homebrew, jamais essayée : brew install --cask ./Outils/bulle.rb
cask "bulle" do
  version "4.3"
  sha256 :no_check
  url "https://github.com/nathanmourat/Bulle/releases/download/v#{version}/Bulle-#{version}.dmg"
  name "Bulle"
  desc "Dock en verre pour Mac"
  homepage "https://github.com/nathanmourat/Bulle"
  depends_on macos: ">= :tahoe"
  app "Bulle.app"
end

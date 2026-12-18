class Osprey < Formula
  desc "Hardware telemetry and system monitor CLI for macOS and Linux"
  homepage "https://github.com/kraloveckey/osprey"
  version "1.2.2"
  license "MIT"

  on_macos do
    if Hardware::CPU.arm?
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-macos-arm64.tar.gz"
      sha256 "71bf4a5e4259fac7a0c9155f0c47bdfdedb561510108155bc53541ef3d806a80"
    else
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-macos-x86_64.tar.gz"
      sha256 "d44f22f80167d14ef8f6a321c9276580e428401ecfb209b20843eec3795bfa5a"
    end
  end

  on_linux do
    if Hardware::CPU.arm?
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-linux-arm64.tar.gz"
      sha256 "d5377aa28410a706ba1c34ad5d67c4c9b1ed0041f87ffe67ca9d0127d899f709"
    else
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-linux-x86_64.tar.gz"
      sha256 "2793a2d7bac5262a82d70888d683cdddbd8cb17805e3ced881d6c97a0256b31c"
    end
  end

  def install
    bin.install "osprey"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/osprey --version")
  end
end

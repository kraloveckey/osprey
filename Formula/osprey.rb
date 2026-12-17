class Osprey < Formula
  desc "Hardware telemetry and system monitor CLI for macOS and Linux"
  homepage "https://github.com/kraloveckey/osprey"
  version "1.2.1"
  license "MIT"

  on_macos do
    if Hardware::CPU.arm?
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-macos-arm64.tar.gz"
      sha256 "e845cc8da36077340408fd5c27d6d316fc98f27794bc875d6dbb3a3c72ba433d"
    else
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-macos-x86_64.tar.gz"
      sha256 "ef5f8d120324b2e791a5221c3ebe85439345b7f8d8d9f935d839cc397e9091c0"
    end
  end

  on_linux do
    if Hardware::CPU.arm?
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-linux-arm64.tar.gz"
      sha256 "4852f061c5004dcd2aae3d1768037461e96b62367cbfe4921306d353e9f715a7"
    else
      url "https://github.com/kraloveckey/osprey/releases/download/v#{version}/osprey-linux-x86_64.tar.gz"
      sha256 "f0f9aeec758c90d2cc3bab2ea4af63e7183b9fb799576eefbc7378b78e8fbe9e"
    end
  end

  def install
    bin.install "osprey"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/osprey --version")
  end
end

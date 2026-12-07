{ lib, buildGo127Module, fetchFromGitHub }:

buildGo127Module {
  pname = "awg-wireproxy";
  version = "2.1.0";

  src = fetchFromGitHub {
    owner = "bropines";
    repo = "awg-wireproxy";
    rev = "02588433b6328171b594d76f3f16bd3404258a83";
    hash = lib.fakeHash;
  };

  vendorHash = lib.fakeHash;
  subPackages = [ "cmd/wireproxy" ];

  meta = {
    description = "Userspace AmneziaWG/WireGuard SOCKS5 proxy";
    homepage = "https://github.com/bropines/awg-wireproxy";
    license = lib.licenses.isc;
    mainProgram = "wireproxy";
    platforms = [ "x86_64-linux" ];
  };
}

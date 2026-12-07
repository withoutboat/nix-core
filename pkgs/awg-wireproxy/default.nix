{ lib, buildGo127Module }:

buildGo127Module {
  pname = "awg-wireproxy";
  version = "2.1.0";

  src = builtins.fetchGit {
    url = "https://github.com/bropines/awg-wireproxy.git";
    rev = "02588433b6328171b594d76f3f16bd3404258a83";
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

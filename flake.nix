{
  inputs = {
    omnixiah.url = "tarball+https://git.tatikoma.dev/omnixiah/omnixiah/archive/master.tar.gz";
  };

  outputs =
    { omnixiah, ... }:
    let
      inherit (omnixiah.inputs) flake-utils;
      inherit (flake-utils.lib) eachSystem allSystems;
    in
    eachSystem allSystems (
      arch:
      let
        pkgs = omnixiah.pkgs.${arch};
      in
      {
        formatter = pkgs.nixfmt;

        devShells.default = pkgs.mkShell {
          name = "mangle-mode";
          packages = with pkgs; [
            coreutils
            findutils
            git
            just
            ripgrep
            ((emacsPackagesFor emacs).emacsWithPackages (_epkgs: [ ]))
          ];
        };
      }
    );
}

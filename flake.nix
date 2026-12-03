{
  description = "iPhone 4 GSM iOS 7.1.2 -> 5.1.1 (9B206) downgrade runbook";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f (import nixpkgs { inherit system; }));
    in {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            bash
            coreutils
            curl
            git
            jq
            python3
            yt-dlp
            deno
            ffmpeg
            unzip
            zip
            xxd
            vim
            libusb1
            libpng
            brotli
            xz
            zstd
            systemd
            readline
            ncurses
            gcc.cc.lib
            binutils
            tmux
            shellcheck
          ];

          shellHook = ''
            echo "iPhone 4 downgrade dev shell"
            echo "Run ./scripts/setup-host.sh to link the kit's bundled libraries."
          '';
        };
      });
    };
}

{
  description = "The RAD Debugger is a native, user-mode, multi-process, graphical debugger";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
        };
        version = "v0.9.27-alpha";
        src = pkgs.fetchFromGitHub {
          owner = "EpicGames";
          repo = "raddebugger";
          rev = version;
          hash = "sha256-qJVRnoETV3aZzvlsOIBbiIWNMJutxzVxz7X8jylLki0=";
        };
        ccFlags = [
          "-mcx16"
          "-I${src}/src/"
          "-I${src}/local/"
          "-D_GNU_SOURCE"
          "-Wall"
          "-Wno-missing-braces"
          "-Wno-unused-function"
          "-Wno-unused-variable"
          "-Wno-unused-but-set-variable"
          "-Wno-unused-value"
          "-D_USE_MATH_DEFINES"
          "-Dstrdup=_strdup"
          "-Dgnu_printf=printf"
        ];
        clangFlags = [
          "-fdiagnostics-absolute-paths"
          "-Wno-for-loop-analysis"
          "-Wno-incompatible-pointer-types-discards-qualifiers"
          "-Wno-initializer-overrides"
          "-Wno-compare-distinct-pointer-types"
          "-Wno-single-bit-bitfield-constant-conversion"
          "-Wno-deprecated-declarations"
          "-Wno-writable-strings"
          "-Wno-unknown-warning-option"
          "-Wno-deprecated-register"
          "-Wno-unused-local-typedef"
          "-msse2"
        ];
        ccLink = [
          "-lpthread"
          "-lm"
          "-lrt"
          "-ldl"
        ];
        nativeBuildInputs = [
          pkgs.llvmPackages.clang
          pkgs.pkg-config
        ];
        buildInputs = [
          pkgs.freetype
          pkgs.libx11
          pkgs.libxext
          pkgs.libGL
        ];
        guiFlags = "$(pkg-config --cflags --libs freetype2 x11 xext gl egl)";
        mkRadTool =
          {
            pname,
            source,
            extraFlags ? "",
            useGui ? false,
          }:
          pkgs.clangStdenv.mkDerivation {
            inherit pname version src;

            inherit nativeBuildInputs buildInputs;

            buildPhase = ''

              mkdir -p build local
              cd build

              $CC -g -O0 \
              ${src}/src/metagen/metagen_main.c \
              ${builtins.concatStringsSep " " ccFlags} \
              ${builtins.concatStringsSep " " clangFlags} \
              ${builtins.concatStringsSep " " ccLink} \
              -o metagen

              ./metagen

              $CC -g -O2 ${source} \
                ${builtins.concatStringsSep " " ccFlags} \
                ${builtins.concatStringsSep " " clangFlags} \
                ${extraFlags} \
                ${builtins.concatStringsSep " " ccLink} \
                ${if useGui then guiFlags else ""} \
                -o ${pname}

              cd ..
            '';

            installPhase = ''
              install -Dm755 build/${pname} $out/bin/${pname}
            '';
          };
      in
      {
        packages = rec {
          raddbg = mkRadTool {
            pname = "raddbg";
            source = "${src}/src/raddbg/raddbg_main.c";
            useGui = true;
          };

          raddbg_non_graphical = mkRadTool {
            pname = "raddbg_non_graphical";
            source = "${src}/src/raddbg/raddbg_main.c";
            useGui = true;
            extraFlags = "-DWM_STUB=1 -DR_BACKEND=R_BACKEND_STUB";
          };

          radbin = mkRadTool {
            pname = "radbin";
            source = "${src}/src/radbin/radbin_main.c";
          };

          radlink = mkRadTool {
            pname = "radlink";
            source = "${src}/src/linker/lnk.c";
          };

          torture = mkRadTool {
            pname = "torture";
            source = "${src}/src/torture/torture_main.c";
            useGui = true;
          };

          default = pkgs.symlinkJoin {
            name = "raddebugger";
            paths = [
              raddbg
              raddbg_non_graphical
              radbin
              radlink
              torture
            ];
          };
        };
        devShells.default = pkgs.mkShell {
          nativeBuildInputs = nativeBuildInputs;
          buildInputs = buildInputs;
          shellHook = ''
            export NIX_DEV_SHELL="raddebugger:${version}";
          '';
        };
      }
    );
}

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
        version = "v0.9.29+";
        src = pkgs.fetchFromGitHub {
          owner = "EpicGames";
          repo = "raddebugger";
          rev = "bcf86a8b60ad7fc97cb9507992e48d41b3c0b921";
          hash = "sha256-PaEDEPChNiUmlFdBaOHCRCcsg3IQnT1/PaUyY89ixrA=";
        };

        # Use relative paths (-I../src/ -I../local/) just like build.sh
        ccFlags = [
          "-mcx16"
          "-I../src/"
          "-I../local/"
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

        # Changed -Og to -O0 to match build.sh debug mode
        buildFlags = [
          "-g"
          "-O0"
          "-DBUILD_DEBUG=1"
          "-DBUILD_GIT_HASH=\\\"${version}\\\""
        ];

        guiFlags = "$(pkg-config --cflags --libs freetype2 x11 xext xfixes gl egl xrandr)";

        nativeBuildInputs = [
          pkgs.llvmPackages.clang
          pkgs.llvmPackages.llvm # Provides llvm-ar
          pkgs.pkg-config
          pkgs.makeWrapper
        ];

        buildInputs = [
          pkgs.freetype
          pkgs.libx11
          pkgs.libxrandr
          pkgs.libxfixes
          pkgs.libxext
          pkgs.libGL
        ];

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

            # Ensure the unpacked source directory is writable so metagen can generate files in src/
            postPatch = ''
              chmod -R u+w .
            '';

            buildPhase = ''
              runHook preBuild

              mkdir -p build local

              # 1. Build and run metagen (generates required headers/tables in ../src)
              cd build
              echo "[building metagen]"
              $CC ../src/metagen/metagen_main.c \
                ${builtins.concatStringsSep " " buildFlags} \
                ${builtins.concatStringsSep " " ccFlags} \
                ${builtins.concatStringsSep " " clangFlags} \
                ${builtins.concatStringsSep " " ccLink} \
                -o metagen
              ./metagen
              cd ..

              # 2. Assemble BLAKE3 using llvm-ar
              echo "[assembling blake3]"
              $CC -c -g -o build/blake3_sse2_x86-64_unix.o   src/third_party/blake3/blake3_sse2_x86-64_unix.S
              $CC -c -g -o build/blake3_sse41_x86-64_unix.o  src/third_party/blake3/blake3_sse41_x86-64_unix.S
              $CC -c -g -o build/blake3_avx2_x86-64_unix.o   src/third_party/blake3/blake3_avx2_x86-64_unix.S
              $CC -c -g -o build/blake3_avx512_x86-64_unix.o src/third_party/blake3/blake3_avx512_x86-64_unix.S
              llvm-ar rs build/blake3.a build/blake3_*_unix.o

              # 3. Compile target with -Wl,--start-group and -latomic
              cd build
              $CC -Wl,--start-group \
                ../${source} \
                ${builtins.concatStringsSep " " buildFlags} \
                ${builtins.concatStringsSep " " ccFlags} \
                ${builtins.concatStringsSep " " clangFlags} \
                ${extraFlags} \
                ${builtins.concatStringsSep " " ccLink} \
                ${if useGui then guiFlags else ""} \
                blake3.a \
                -latomic \
                -Wl,--end-group \
                -o ${pname}
              cd ..

              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall

              install -Dm755 build/${pname} $out/bin/${pname}

              wrapProgram $out/bin/${pname} \
                --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.llvmPackages.libllvm ]}

              runHook postInstall
            '';
          };
      in
      {
        packages = rec {
          raddbg = mkRadTool {
            pname = "raddbg";
            source = "src/raddbg/raddbg_main.c";
            extraFlags = "-DLNX_WM_ICON=1";
            useGui = true;
          };

          raddbg_non_graphical = mkRadTool {
            pname = "raddbg_non_graphical";
            source = "src/raddbg/raddbg_main.c";
            useGui = true;
            extraFlags = "-DWM_STUB=1 -DR_BACKEND=R_BACKEND_STUB";
          };

          radbin = mkRadTool {
            pname = "radbin";
            source = "src/radbin/radbin_main.c";
          };

          radlink = mkRadTool {
            pname = "radlink";
            source = "src/linker/lnk.c";
          };

          torture = mkRadTool {
            pname = "torture";
            source = "src/torture/torture_main.c";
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
          nativeBuildInputs = nativeBuildInputs ++ [ pkgs.llvmPackages.libllvm ];
          buildInputs = buildInputs;
          shellHook = ''
            export NIX_DEV_SHELL="raddebugger:${version}";
          '';
        };
      }
    );
}

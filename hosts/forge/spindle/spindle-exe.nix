{ fetchurl, spindle }:
let
  rev = "f8592ab2bee3f615bde226cb23b0f4b76dc4ccfce717c1ba0d190201abfe4370";
  archive = fetchurl {
    name = "spindle-exe-${rev}.tar.gz";
    url = "https://tangled.org/did:plc:gqpmmwx4cxyxgpoohhztsr5v/archive/${rev}.tar.gz?prefix=spindle-exe";
    hash = "sha256-0NyJKlILKNwTP+RfNWdJLD8U2I7tCU3CBaYbKXpM1Gs=";
  };
in
spindle.overrideAttrs (old: {
  # Compile the adapter inside core's module. Keep upstream's gomod2nix
  # vendor tree, Go toolchain, sqlite build tags and hydrant-ffi linkage.
  postPatch = (old.postPatch or "") + ''
    tar -xzf ${archive} -C "$TMPDIR"
    adapter="$TMPDIR/spindle-exe"
    patch --fuzz=0 -p1 < "$adapter/patches/spindle-v1.20.1.patch"
    mkdir -p spindle/exe/stockexe
    cp "$adapter"/*.go spindle/exe/
    cp "$adapter"/stockexe/*.go spindle/exe/stockexe/
    substituteInPlace cmd/spindle/main.go spindle/exe/stockexe/register.go \
      --replace-fail tangled.org/babariviere.com/spindle-exe tangled.org/core/spindle/exe
  '';
  ldflags = (old.ldflags or []) ++ [
    "-X main.releaseVersion=guest"
    "-X main.releaseRevision=${rev}"
  ];
  postInstall = (old.postInstall or "") + ''
    test "$("$out/bin/spindle" --version)" = "spindle-exe guest ${rev} (Spindle v1.20.1)"
  '';
})

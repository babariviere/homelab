# Import into a dedicated NixOS guest, not the bootc host.
# The guest flake must provide inputs.tangled, pinned by its flake.lock.
{ inputs, pkgs, ... }: let
  atticKey = "/var/lib/secrets/spindle-attic.pem";
  atticEnv = "/run/spindle-attic/public.env";
  atticURL = "http://127.0.0.1:8080";
  exeMount = "/run/spindlecreds/export";
  # Carry common tools in the immutable guest store, not on the job's PATH.
  # Each workflow still selects and activates its own dependencies.
  ciSystem = inputs.tangled.nixosConfigurations.spindle-nixos.extendModules {
    modules = [ ({ pkgs, ... }: {
      system.extraDependencies = with pkgs; [
        nodejs_22 pnpm just ripgrep patchelf curl gnutar zstd gzip ast-grep jq yq-go mise
      ];
    }) ];
  };
  ciImage = inputs.tangled.packages.x86_64-linux.spindle-nixos-image.override {
    nixosSystem = ciSystem;
  };
in {
  imports = [ inputs.tangled.nixosModules.spindle ];
  services.tangled.spindle = {
    enable = true;
    server.hostname = "spindle.example.invalid";
    server.owner = "did:example:operator";
    keyPath = "/var/lib/secrets/spindle-key.pem";
    contact.email = "admin@example.invalid";
    artifactStores.s3.bucket = "";
    cache = {
      backend = "disk";
      maxBytes = 10000000000; # 10 GB shared across workflow caches
    };
    pipelines.nixCache.readUrls = [ "https://cache.nixos.org" ];
    pipelines.nixCache.attic = {
      url = atticURL;
      keyPath = atticKey;
      maxMiB = 4096; # Uncompressed NARs, separate from workflow archives.
    };
  };
  services.atticd = {
    enable = true;
    environmentFile = atticEnv;
    settings = {
      listen = "127.0.0.1:8080";
      api-endpoint = "${atticURL}/";
      require-proof-of-possession = true;
    };
  };
  # Attic verifies tokens. Only spindle needs the persistent signing key.
  systemd.services.spindle-attic-key = {
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      RuntimeDirectory = "spindle-attic";
      UMask = "0077";
    };
    script = ''
      set -euo pipefail
      install -d -m 0700 /var/lib/secrets
      if ! test -e ${atticKey}; then
        ${pkgs.openssl}/bin/openssl genrsa -traditional -out ${atticKey}.new 4096
        mv ${atticKey}.new ${atticKey}
      fi
      {
        printf 'ATTIC_SERVER_TOKEN_RS256_PUBKEY_BASE64='
        ${pkgs.openssl}/bin/openssl rsa -in ${atticKey} -pubout | base64 -w0
        printf '\n'
      } > ${atticEnv}
    '';
  };
  systemd.services.atticd = {
    requires = [ "spindle-attic-key.service" ];
    after = [ "spindle-attic-key.service" ];
  };
  # Outer coordinator VM only. sharedDirectories does not expose QEMU's
  # readonly option. Keep this device out of ciSystem and all job launchers.
  virtualisation.vmVariant = {
    virtualisation.qemu.options = [
      "-virtfs local,path=/run/spindle-exe-export,mount_tag=spindleexe,security_model=none,readonly=on,multidevs=remap"
    ];
    systemd.mounts = [{
      what = "spindleexe";
      where = exeMount;
      type = "9p";
      options = "trans=virtio,version=9p2000.L,ro,nodev,nosuid,noexec";
      mountConfig.DirectoryMode = "0700";
    }];
    systemd.services.spindle = {
      # Start only with the 9p mount active, never from a fallback directory.
      bindsTo = [ "run-spindlecreds-export.mount" ];
      after = [ "run-spindlecreds-export.mount" ];
      serviceConfig = {
        LoadCredential = "spindle-exe-token:${exeMount}/spindle-exe-token";
        Environment = [
          "SPINDLE_EXE_TOKEN_FILE=%d/spindle-exe-token"
          "SPINDLE_EXE_INSTANCE_TAG=spindle-ci"
          # The adapter creates its private journal on first use.
          "SPINDLE_EXE_STATE_DIR=/var/lib/spindle/exe-leases"
        ];
      };
    };
  };
  systemd.services.spindle = {
    # The upload verifier runs "nix store verify" before forwarding to Attic.
    environment.NIX_CONFIG = "extra-experimental-features = nix-command";
    requires = [ "spindle-attic-key.service" ];
    wants = [ "atticd.service" ];
    after = [ "spindle-attic-key.service" "atticd.service" ];
  };
  systemd.tmpfiles.rules = [
    "L+ /var/lib/spindle/images/nixos - - - - ${ciImage}"
  ];
}

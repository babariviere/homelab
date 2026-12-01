# Import into a dedicated NixOS guest, not the bootc host.
# The guest flake must provide inputs.tangled, pinned by its flake.lock.
{ inputs, pkgs, ... }: let
  atticKey = "/var/lib/secrets/spindle-attic.pem";
  atticEnv = "/run/spindle-attic/public.env";
  atticURL = "http://127.0.0.1:8080";
in {
  imports = [ inputs.tangled.nixosModules.spindle ];
  services.tangled.spindle = {
    enable = true;
    server.hostname = "spindle.babariviere.com";
    server.owner = "did:plc:pa6hwniwfxtdh6ryrrq26kkl";
    keyPath = "/var/lib/secrets/spindle-key.pem";
    contact.email = "me@babariviere.com";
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
  systemd.services.spindle = {
    requires = [ "spindle-attic-key.service" ];
    wants = [ "atticd.service" ];
    after = [ "spindle-attic-key.service" "atticd.service" ];
  };
  systemd.tmpfiles.rules = [
    "L+ /var/lib/spindle/images/nixos - - - - ${inputs.tangled.packages.x86_64-linux.spindle-nixos-image}"
  ];
}

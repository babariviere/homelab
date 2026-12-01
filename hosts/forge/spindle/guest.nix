# Import into a dedicated NixOS guest, not the bootc host.
# The guest flake must provide inputs.tangled, pinned by its flake.lock.
{ inputs, ... }: {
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
  };
  systemd.tmpfiles.rules = [
    "L+ /var/lib/spindle/images/nixos - - - - ${inputs.tangled.packages.x86_64-linux.spindle-nixos-image}"
  ];
}

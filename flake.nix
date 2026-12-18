{
  description = "crow: Shiny development helpers";

  inputs = {
    nullkomma.url = "https://flakehub.com/f/dataheld/nullkomma/0.1.*";
    nixpkgs.follows = "nullkomma/nixpkgs";
    maxheld = {
      url = "https://flakehub.com/f/dataheld/maxheld/0.1.*";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs:
    inputs.nullkomma.lib.mkFlake { inherit inputs; } (
      { config, lib, ... }:
      {
        # macOS Chrome needs the login user; run its browser tests in nix develop.
        flake.checks.aarch64-darwin = lib.mkForce (
          removeAttrs config.allSystems.aarch64-darwin.checks [ "r-test" ]
        );
        nullkomma.brand = inputs.maxheld;
        nullkomma.cloudflareSite = {
          enable = true;
          domain = "maxheld.de";
          worker = "crow";
        };
        # CI and deployment use project-owned workflows.
        nullkomma.github.enable = false;
        nullkomma.r.enable = true;
        nullkomma.r.cranBound = false;
        nullkomma.r.shiny = {
          enable = true;
          function = "counter_button_app";
        };
        nullkomma.r.pkgdown.brand.enable = true;

        perSystem =
          { ... }:
          let
            testEnvironment = {
              TESTTHAT_CPUS = "1";
            };
          in
          {
            nullkomma.devShell.env = testEnvironment;
            process-compose.dev.settings.processes = {
              r-check.environment = testEnvironment;
              r-test.environment = testEnvironment;
            };
            # Adopts the Worker deployed before cloudflare_worker;
            # a no-op once the Worker is in the state.
            terranix.terranixConfigurations.deploy.modules = [
              {
                import = [
                  {
                    to = "cloudflare_worker.site";
                    id = "\${var.account_id}/${config.nullkomma.cloudflareSite.worker}";
                  }
                ];
              }
            ];
          };
      }
    );
}

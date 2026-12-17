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
          { config, ... }:
          let
            testEnvironment = {
              TESTTHAT_CPUS = "1";
            };
          in
          {
            # Serves crow's MCP tools with the R, library and crow code
            # of the checkout where the client starts the server.
            # Only a tool call's child processes load the package at its `path`.
            # The Claude desktop app starts the server in the main checkout,
            # also for worktree sessions:
            # test changes to R/mcp.R with `nk r-test`, not with this server.
            nullkomma.agents.mcpServers.crow = {
              type = "stdio";
              command = lib.getExe' config.nullkomma.r.package "Rscript";
              args = [
                "--vanilla"
                "-e"
                "pkgload::load_all(quiet = TRUE); crow_mcp_server()"
              ];
            };
            nullkomma.devShell.env = testEnvironment;
            process-compose.dev.settings.processes = {
              r-check.environment = testEnvironment;
              r-test.environment = testEnvironment;
            };
          };
      }
    );
}

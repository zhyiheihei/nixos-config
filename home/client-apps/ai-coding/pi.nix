{
  pkgs,
  osConfig,
  LT,
  lib,
  config,
  inputs,
  ...
}:
let
  context = builtins.concatStringsSep "\n" (
    builtins.map (f: "# ${builtins.baseNameOf f}\n" + builtins.readFile f) (LT.ls ./rules)
  );

  llamaSwapModels = lib.filterAttrs (
    _: m: m.mode == "chat" && m._cmd != null
  ) LT.nixosConfigurations."ml-laptop".config.lantian.llama-swap.models;

  workbuddyModels = lib.importJSON (inputs.secrets + "/llm-providers/apis/workbuddy.json");
in
{
  programs.pi-coding-agent = {
    enable = true;
    package = pkgs.llm-agents.pi.override {
      useBun = false;
    };
    # # Not implemented correctly in home manager
    # configDir = "${config.xdg.configHome}/pi/agent";
    inherit context;

    extraPackages = [ pkgs.nodejs ];

    settings = {
      # grep/find built-ins are disabled here; the pi-fff package below replaces
      # them with ffgrep/fffind/fff-multi-grep. codemode and tool_search are
      # built-in extensions, off by default.
      defaultTools = [
        "+ls"
        "+codemode"
        "+tool_search"
      ];
      quietStartup = true;
      tuiMode = "regular";
      collapseChangelog = true;
      enableInstallTelemetry = false;
      enableAnalytics = false;
      defaultProvider = "cliproxyapi";
      defaultModel = "deepseek-v4.1-flash";
      defaultThinkingLevel = "high";
      showCacheMissNotices = false;

      steeringMode = "all";
      followUpMode = "all";
      doubleEscapeAction = "tree";
      treeFilterMode = "user-only";

      compaction.enabled = false; # Handled by magic context plugin

      retry = {
        enabled = true;
        maxRetries = 3;
        baseDelayMs = 2000;
        provider = {
          timeoutMs = 3600 * 1000;
          maxRetries = 3;
          maxRetryDelayMs = 60 * 1000;
        };
      };

      packages = [
        # keep-sorted start
        "npm:@cortexkit/pi-magic-context"
        "npm:@ff-labs/pi-fff"
        "npm:@gamaraan/ask-tool"
        "npm:@mjakl/pi-subagent"
        "npm:@moguw/pi-session-migrate"
        "npm:@monotykamary/pi-tps"
        "npm:@narumitw/pi-goal"
        "npm:@router-for-me/pi-cliproxyapi-provider"
        "npm:pi-btw"
        "npm:pi-copy-message"
        "npm:pi-fast-resume"
        "npm:pi-handoff"
        "npm:pi-nix-build"
        "npm:pi-ollama-cloud"
        "npm:pi-secret-mask"
        "npm:pi-simplify"
        # keep-sorted end
      ];
    };
  };

  # Pi loads TS extensions through jiti, whose transpile cache lives in
  # $TMPDIR/jiti. /tmp is tmpfs here, so the cache is wiped on every reboot
  # and the first pi launch after boot recompiles ~400 modules (~14 s).
  # Symlink the cache to a persistent location; verified:
  # cold 14.4 s -> warm 1.8 s, and with the symlink warm stays 1.8 s.
  home.activation.link-jiti-cache = lib.optionalString (config.home.username == "zhyi") ''
    mkdir -p "$HOME/.cache/jiti"
    # jiti may have created a real directory before this link existed
    if [ -d /tmp/jiti ] && [ ! -L /tmp/jiti ]; then
      rm -rf /tmp/jiti
    fi
    ln -sfn "$HOME/.cache/jiti" /tmp/jiti
  '';

  home.file.".pi/agent/mcp.json".text = builtins.toJSON {
    mcpServers = lib.mapAttrs (_: server: server // { exposure = "direct"; }) (
      osConfig.lantian.mcp.mcpServers or { }
    );
  };
  programs.pi-coding-agent.models = {
    "$schema" = "https://pi.dev/schemas/models.schema.json";
    providers.llama-swap = {
      name = "llama-swap (ml-laptop)";
      baseUrl = "https://llama-swap.ml-laptop.zhyi.xin/v1";
      api = "openai-completions";
      apiKey = "llama-swap";
      models = lib.mapAttrsToList (
        id: m:
        {
          inherit id;
          inherit (m) name maxTokens;
          contextWindow = m.ctxSize;
        }
        // lib.optionalAttrs m.thinking { reasoning = true; }
        // lib.optionalAttrs m.vision {
          input = [
            "text"
            "image"
          ];
        }
      ) llamaSwapModels;
    };
    providers.workbuddy = {
      name = "workbuddy (chromebox)";
      baseUrl = "https://workbuddy2api.chromebox.zhyi.xin/v1";
      api = "openai-completions";
      apiKey = "!cat ${osConfig.sops.secrets.pi-workbuddy-api-key.path}";
      models = map (
        m:
        {
          id = m.name;
          inherit (m) name;
          contextWindow = m.contextLength;
        }
        // lib.optionalAttrs ((m.thinkingLevels or [ ]) != [ ]) { reasoning = true; }
        // lib.optionalAttrs ((m.inputModalities or [ ]) != [ ]) { input = m.inputModalities; }
      ) workbuddyModels;
    };
  };
}

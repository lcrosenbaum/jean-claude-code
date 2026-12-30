# @relation(REQ-EXT-003, scope=file)
# @relation(REQ-EXT-004, scope=file)
# @relation(REQ-EXT-005, scope=file)
{ config, lib, ... }:
let
  cfg = config.programs.agents;

  skillsRoot = cfg._internal.flakeRoot + "/skills";
  rootEntries = builtins.readDir skillsRoot;
  categoryNames = builtins.filter
    (name: rootEntries.${name} == "directory")
    (builtins.attrNames rootEntries);

  discoverCategorySkills = cat:
    let
      catDir = skillsRoot + "/${cat}";
      entries = builtins.readDir catDir;
    in
    builtins.filter
      (name: entries.${name} == "directory" && builtins.pathExists (catDir + "/${name}/SKILL.md"))
      (builtins.attrNames entries);

  populatedCategories = builtins.filter
    (cat: discoverCategorySkills cat != [ ])
    categoryNames;

  bundledSources = builtins.listToAttrs (map (cat: {
    name = "jcc-${cat}";
    value = {
      path = skillsRoot + "/${cat}";
    };
  }) populatedCategories);

  bundledSkillNames = lib.flatten (map discoverCategorySkills populatedCategories);

  managedTargetDirs =
    lib.optional cfg.claude.enable "${config.home.homeDirectory}/.claude/skills"
    ++ lib.optional cfg.antigravity.enable cfg.skills.antigravityDest
    ++ lib.optional cfg.opencode.enable "${config.home.homeDirectory}/.config/opencode/skills";
in
{
  config = lib.mkIf (cfg.enable && cfg.skills.enable) {
    home.activation.jccPrepareSkillsDirs = lib.hm.dag.entryBetween [ "agent-skills" ] [ "writeBoundary" ] ''
      backup_if_unmanaged() {
        dir="$1"
        if [ -d "$dir" ] && [ ! -L "$dir" ] && [ ! -f "$dir/.agent-skills-managed.json" ]; then
          if [ -n "$(ls -A "$dir" 2>/dev/null || true)" ]; then
            ts="$(date +%Y%m%d%H%M%S)"
            backup="''${dir}.pre-agent-skills.''${ts}"
            echo "jean-claude-code: backing up unmanaged skills dir $dir to $backup"
            run mv "$dir" "$backup"
          fi
        fi
      }
      ${lib.concatMapStringsSep "\n" (dir: ''backup_if_unmanaged "${dir}"'') managedTargetDirs}
    '';

    programs.agent-skills = {
      enable = true;

      sources = bundledSources // cfg.skills.extraSources;

      skills.enable =
        (lib.optionals cfg.skills.enableAllBundled bundledSkillNames)
        ++ cfg.skills.extraEnable;

      targets = {
        claude.enable = cfg.claude.enable;
        opencode.enable = cfg.opencode.enable;
        antigravity = {
          enable = cfg.antigravity.enable;
          dest = cfg.skills.antigravityDest;
        };
      };
    };
  };
}

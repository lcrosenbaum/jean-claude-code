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
in
{
  config = lib.mkIf (cfg.enable && cfg.skills.enable) {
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

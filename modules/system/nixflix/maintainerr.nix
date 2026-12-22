let
  subdomain = "cleanup";
in
{
  dns.records.${subdomain}.host = "homelab";

  flake.modules.nixos.homelab =
    { config, ... }:
    let
      staleDays = "15552000"; # 180 days in seconds
    in
    {
      system.backup.paths = [ config.nixflix.maintainerr.dataDir ];

      nixflix.maintainerr = {
        enable = true;
        inherit subdomain;

        settings.forceJellyfinToIgnoreEmptyMediaFolders = true;

        rules = [
          {
            name = "Movies To Delete";
            description = "Deletes movies that have been watched or have been around for too long.";
            library = "Movies";
            dataType = "movie";
            radarrServerName = "Radarr";
            arrAction = "DELETE";
            collection = {
              deleteAfterDays = 14;
              overlayEnabled = true;
            };
            rules = [
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                firstVal = [
                  6
                  42
                ];
                action = 2;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = "23328000";
                };
                operator = "1";
                firstVal = [
                  6
                  0
                ];
                action = 5;
                section = 0;
              }
              {
                operator = "0";
                firstVal = [
                  6
                  39
                ];
                action = 19;
                section = 1;
              }
            ];
          }
          {
            name = "Show Seasons To Delete";
            description = "Deletes entire seasons that have been around for too long.";
            library = "Shows";
            dataType = "season";
            cleanupLeftoverFolders = true;
            arrAction = "DELETE";
            sonarrServerName = "Sonarr";
            collection = {
              deleteAfterDays = 2;
              overlayEnabled = true;
            };
            rules = [
              {
                firstVal = [
                  6
                  7
                ];
                action = 19;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = staleDays;
                };
                operator = "0";
                firstVal = [
                  6
                  0
                ];
                action = 5;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = staleDays;
                };
                operator = "1";
                firstVal = [
                  6
                  7
                ];
                action = 5;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = "0";
                };
                operator = "1";
                firstVal = [
                  2
                  1
                ];
                action = 2;
                section = 1;
              }
              {
                lastVal = [
                  6
                  15
                ];
                operator = "1";
                firstVal = [
                  6
                  14
                ];
                action = 2;
                section = 1;
              }
              {
                operator = "0";
                firstVal = [
                  6
                  41
                ];
                action = 19;
                section = 2;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "0";
                firstVal = [
                  2
                  16
                ];
                action = 2;
                section = 3;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "1";
                firstVal = [
                  2
                  17
                ];
                action = 2;
                section = 3;
              }
            ];
          }
          {
            name = "Anime Seasons To Delete";
            description = "Deletes entire seasons that have been around for too long.";
            library = "Anime";
            dataType = "season";
            cleanupLeftoverFolders = true;
            arrAction = "DELETE";
            sonarrServerName = "Sonarr Anime";
            collection = {
              deleteAfterDays = 2;
              overlayEnabled = true;
            };
            rules = [
              {
                firstVal = [
                  6
                  7
                ];
                action = 19;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = staleDays;
                };
                operator = "0";
                firstVal = [
                  6
                  0
                ];
                action = 5;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = staleDays;
                };
                operator = "1";
                firstVal = [
                  6
                  7
                ];
                action = 5;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 0;
                  value = "0.0";
                };
                operator = "1";
                firstVal = [
                  2
                  1
                ];
                action = 2;
                section = 1;
              }
              {
                lastVal = [
                  6
                  15
                ];
                operator = "1";
                firstVal = [
                  6
                  14
                ];
                action = 2;
                section = 1;
              }
              {
                operator = "0";
                firstVal = [
                  6
                  41
                ];
                action = 19;
                section = 2;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "0";
                firstVal = [
                  2
                  16
                ];
                action = 2;
                section = 3;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "1";
                firstVal = [
                  2
                  17
                ];
                action = 2;
                section = 3;
              }
            ];
          }
          {
            name = "Shows To Delete";
            description = "Deletes shows that have had all episodes removed by other rules and are ended.";
            library = "Shows";
            dataType = "show";
            arrAction = "DELETE";
            sonarrServerName = "Sonarr";
            collection = {
              deleteAfterDays = 14;
              overlayEnabled = true;
            };
            rules = [
              {
                customVal = {
                  ruleTypeId = 0;
                  value = "0";
                };
                firstVal = [
                  2
                  1
                ];
                action = 2;
                section = 0;
              }
              {
                lastVal = [
                  6
                  15
                ];
                operator = "1";
                firstVal = [
                  6
                  14
                ];
                action = 2;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "0";
                firstVal = [
                  2
                  7
                ];
                action = 2;
                section = 0;
              }
              {
                operator = "0";
                firstVal = [
                  6
                  40
                ];
                action = 19;
                section = 1;
              }
            ];
          }
          {
            name = "Anime To Delete";
            description = "Deletes anime that have had all episodes removed by other rules and are ended.";
            library = "Anime";
            dataType = "show";
            arrAction = "DELETE";
            sonarrServerName = "Sonarr Anime";
            collection = {
              deleteAfterDays = 14;
              overlayEnabled = true;
            };
            rules = [
              {
                firstVal = [
                  2
                  1
                ];
                action = 19;
                section = 0;
              }
              {
                lastVal = [
                  6
                  15
                ];
                operator = "1";
                firstVal = [
                  6
                  14
                ];
                action = 2;
                section = 0;
              }
              {
                customVal = {
                  ruleTypeId = 3;
                  value = "1";
                };
                operator = "0";
                firstVal = [
                  2
                  7
                ];
                action = 2;
                section = 0;
              }
              {
                operator = "0";
                firstVal = [
                  6
                  40
                ];
                action = 19;
                section = 1;
              }
            ];
          }
          {
            name = "Show Episodes To Delete";
            library = "Shows";
            dataType = "episode";
            arrAction = "DELETE";
            sonarrServerName = "Sonarr";
            collection = {
              deleteAfterDays = 14;
              overlayEnabled = true;
            };
            rules = [
              {
                customVal = {
                  ruleTypeId = 2;
                  value = ''["Show Seasons to Delete"]'';
                };
                firstVal = [
                  6
                  26
                ];
                action = 10;
                section = 0;
              }
            ];
          }
          {
            name = "Anime Episodes To Delete";
            library = "Anime";
            dataType = "episode";
            arrAction = "DELETE";
            sonarrServerName = "Sonarr Anime";
            collection = {
              deleteAfterDays = 14;
              overlayEnabled = true;
            };
            rules = [
              {
                customVal = {
                  ruleTypeId = 2;
                  value = ''["Anime Seasons to Delete"]'';
                };
                firstVal = [
                  6
                  26
                ];
                action = 10;
                section = 0;
              }
            ];
          }
        ];

        overlays = {
          settings.enabled = true;

          templates = [
            {
              name = "\"The\" Classic Pill";
              description = "Rounded pill in the top-left corner showing \"Leaving <date>\"";
              mode = "poster";
              canvasWidth = 1000;
              canvasHeight = 1500;
              isDefault = true;
              elements = [
                {
                  id = "pill-bg";
                  type = "shape";
                  x = 30;
                  y = 60;
                  width = 500;
                  height = 80;
                  rotation = 0;
                  layerOrder = 0;
                  opacity = 1;
                  visible = true;
                  shapeType = "rectangle";
                  fillColor = "#B20710";
                  strokeColor = null;
                  strokeWidth = 0;
                  cornerRadius = 35;
                }
                {
                  id = "pill-text";
                  type = "variable";
                  x = 30;
                  y = 60;
                  width = 500;
                  height = 80;
                  rotation = 0;
                  layerOrder = 1;
                  opacity = 1;
                  visible = true;
                  segments = [
                    {
                      type = "text";
                      value = "Leaving ";
                    }
                    {
                      type = "variable";
                      field = "date";
                    }
                  ];
                  fontFamily = "Inter";
                  fontPath = "Inter-Bold.ttf";
                  fontSize = 56;
                  fontColor = "#FFFFFF";
                  fontWeight = "bold";
                  textAlign = "center";
                  verticalAlign = "middle";
                  backgroundColor = null;
                  backgroundRadius = 0;
                  backgroundPadding = 0;
                  shadow = true;
                  uppercase = false;
                  dateFormat = "MMM d";
                  language = "en-US";
                  enableDaySuffix = false;
                  textToday = "today";
                  textDay = "in 1 day";
                  textDays = "in {0} days";
                }
              ];
            }
            {
              name = "\"The\" Title Card Pill";
              description = "Rounded pill overlay for title cards (episodes) showing \"Leaving <date>\"";
              mode = "titlecard";
              canvasWidth = 1920;
              canvasHeight = 1080;
              isDefault = true;
              elements = [
                {
                  id = "tc-pill-bg";
                  type = "shape";
                  x = 40;
                  y = 40;
                  width = 500;
                  height = 80;
                  rotation = 0;
                  layerOrder = 0;
                  opacity = 1;
                  visible = true;
                  shapeType = "rectangle";
                  fillColor = "#B20710";
                  strokeColor = null;
                  strokeWidth = 0;
                  cornerRadius = 35;
                }
                {
                  id = "tc-pill-text";
                  type = "variable";
                  x = 40;
                  y = 40;
                  width = 500;
                  height = 80;
                  rotation = 0;
                  layerOrder = 1;
                  opacity = 1;
                  visible = true;
                  segments = [
                    {
                      type = "text";
                      value = "Leaving ";
                    }
                    {
                      type = "variable";
                      field = "date";
                    }
                  ];
                  fontFamily = "Inter";
                  fontPath = "Inter-Bold.ttf";
                  fontSize = 56;
                  fontColor = "#FFFFFF";
                  fontWeight = "bold";
                  textAlign = "center";
                  verticalAlign = "middle";
                  backgroundColor = null;
                  backgroundRadius = 0;
                  backgroundPadding = 0;
                  shadow = true;
                  uppercase = false;
                  dateFormat = "MMM d";
                  language = "en-US";
                  enableDaySuffix = false;
                  textToday = "today";
                  textDay = "in 1 day";
                  textDays = "in {0} days";
                }
              ];
            }
          ];
        };
      };
    };
}

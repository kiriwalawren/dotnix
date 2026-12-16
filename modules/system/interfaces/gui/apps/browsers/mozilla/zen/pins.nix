{
  # ⚠ close Zen before home-manager switch
  # (activation script needs exclusive access to modify zen-sessions.jsonlz4)
  flake.modules.homeManager.gui.programs.zen-browser.profiles.default = {
    pinsForce = true;
    pinsForceAction = "remove";
    pins = {
      "Proton Email" = {
        url = "https://mail.proton.me";
        position = 101;
        isEssential = true;
      };
      "Proton Calendar" = {
        url = "https://calendar.proton.me";
        position = 102;
        isEssential = true;
      };
      "Outlook Email" = {
        url = "https://outlook.cloud.microsoft/mail";
        position = 103;
        isEssential = true;
      };
      "Clickup" = {
        url = "https://app.clickup.com/9014274601/v/li/901404866727";
        position = 104;
        isEssential = true;
      };
      "WhatsApp" = {
        url = "https://web.whatsapp.com";
        position = 105;
        isEssential = true;
      };
      "Google Messages" = {
        url = "https://messages.google.com/web/conversations";
        position = 106;
        isEssential = true;
      };
      "dotnix" = {
        url = "https://github.com/kiriwalawren/dotnix";
        position = 200;
      };
      "Nixflix" = {
        url = "https://github.com/kiriwalawren/nixflix";
        position = 201;
      };
      "Eimer" = {
        url = "https://github.com/FreeWaveTechnologies/eimer";
        position = 202;
      };
    };
  };
}

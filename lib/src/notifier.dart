/// The page of the hidden app that posts an app's banners: webOS lets only a
/// JavaScript app post one. The app launches it with `{"title", "body"}`, or
/// `{"clear": true}`; a tap on the banner launches it with `{"open": true}`.
String notifierPage(String appId) =>
    '''
<!DOCTYPE html>
<html><head><meta charset="utf-8"><script>
function heard() {
  var p = {};
  try { p = JSON.parse(PalmSystem.launchParams || "{}"); } catch (e) {}
  if (p.open) {
    var bus = new PalmServiceBridge();
    bus.call("palm://com.palm.applicationManager/launch", JSON.stringify({id: "$appId"}));
    window.bus = bus;
    return;
  }
  PalmSystem.clearBannerMessages();
  if (p.clear || !p.title) return;
  var message = p.body ? p.title + " - " + p.body : p.title;
  PalmSystem.addBannerMessage(message, JSON.stringify({open: true}), "icon.png", "");
}
window.Mojo = {relaunch: function () { heard(); return true; }};
window.onload = heard;
</script></head><body></body></html>
''';

import 'dart:convert';

/// The page Accounts shows in place of a sign-in form for the app's account
/// type, to add one or to change one: the app does its own signing in.
String accountPage(String title) {
  final text = jsonEncode('Add or change this sign-in from inside $title.');
  final heading = jsonEncode(title);
  return '''
<!DOCTYPE html>
<html><head><meta charset="utf-8">
<script src="/usr/palm/frameworks/enyo/0.10/framework/enyo.js" type="text/javascript"></script>
</head><body><script type="text/javascript">
enyo.kind({
  name: "AccountPage",
  kind: "VFlexBox",
  className: "enyo-bg",
  width: "100%",
  components: [
    {kind: "Toolbar", pack: "center", className: "enyo-toolbar-light", components: [
      {name: "heading", kind: "Control"}
    ]},
    {flex: 1, components: [{name: "text", style: "margin: 24px; text-align: center;"}]},
    {kind: "Toolbar", className: "enyo-toolbar-light", pack: "center", components: [
      {kind: "Button", caption: "Back", onclick: "back"}
    ]},
    {kind: "CrossAppResult"}
  ],
  create: function () {
    this.inherited(arguments);
    this.\$.heading.setContent($heading);
    this.\$.text.setContent($text);
  },
  back: function () {
    this.\$.crossAppResult.sendResult({returnValue: false});
  }
});
new AccountPage().renderInto(document.body);
</script></body></html>
''';
}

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
